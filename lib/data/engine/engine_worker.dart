import 'dart:async';
import 'dart:isolate';

import 'package:multistockfish/multistockfish.dart';

import '../../domain/engine/uci_protocol.dart';
import 'engine_protocol.dart';

/// Synchronous entry point for [Isolate.spawn]. The future returned by
/// [engineWorkerMain] keeps running because its ports keep the isolate alive.
void engineWorkerEntry(WorkerInit init) {
  engineWorkerMain(init);
}

/// Entry point of the engine worker isolate.
///
/// The native Stockfish engine runs on its own native threads (provided by
/// `multistockfish`), and this isolate owns its lifetime: it starts Stockfish,
/// streams UCI output back to the main isolate, forwards commands, and makes
/// sure `quit` goes through `dispose()` when the worker is shut down. Keeping
/// the session here means a problem starting or running the engine cannot take
/// the UI isolate down with it.
Future<void> engineWorkerMain(WorkerInit init) async {
  final main = init.toMain;
  final receive = ReceivePort();
  main.send(WorkerPort(receive.sendPort));

  Stockfish? engine;
  StreamSubscription<String>? subscription;
  var quitting = false;
  var ready = false;

  void handleLine(String line) {
    if (line.isEmpty) return;
    if (line.startsWith('info ')) {
      final info = Uci.parseInfo(line);
      if (info != null) {
        main.send(WorkerInfo(info));
      } else {
        main.send(WorkerLog(line));
      }
      return;
    }
    if (line.startsWith('bestmove')) {
      final best = Uci.parseBestMove(line);
      if (best != null) {
        main.send(WorkerBestMove(best));
      } else {
        main.send(WorkerLog(line));
      }
      return;
    }
    if (line == 'readyok') {
      main.send(const WorkerReadyOk());
      return;
    }
    if (line.startsWith('option name ')) {
      final option = Uci.parseOption(line);
      if (option != null) {
        main.send(WorkerOption(option));
        return;
      }
    }
    main.send(WorkerLog(line));
  }

  await for (final message in receive) {
    switch (message) {
      case WorkerStart():
        if (engine != null) {
          main.send(const WorkerFailed('Engine already started in this worker.', fatal: false));
          continue;
        }
        try {
          final flavor = switch (message.flavor) {
            'latest' => StockfishFlavor.latestNoNNUE,
            'variant' => StockfishFlavor.variant,
            _ => StockfishFlavor.light,
          };
          final Stockfish created;
          if (flavor == StockfishFlavor.latestNoNNUE) {
            created = await Stockfish.create(
              flavor: flavor,
              nnuePath: message.nnuePath,
              onStdout: handleLine,
            );
          } else {
            created = await Stockfish.create(
              flavor: flavor,
              onStdout: handleLine,
            );
          }
          engine = created;
          ready = true;
          subscription = created.stdout.listen(handleLine);
          created.state.addListener(() {
            if (quitting) return;
            final state = created.state.value;
            if (state == StockfishState.error) {
              main.send(const WorkerFailed('Stockfish reported a fatal error.', fatal: true));
            } else if (state == StockfishState.disposed) {
              main.send(const WorkerExited(code: 0));
            }
          });
          main.send(const WorkerReady());
        } catch (error, stack) {
          main.send(WorkerFailed('Could not start Stockfish: $error', fatal: true));
          main.send(WorkerLog('start failed: $error\n$stack'));
        }

      case WorkerSend():
        final current = engine;
        if (current == null || !ready || current.state.value != StockfishState.ready) {
          main.send(WorkerLog('dropped command (engine not ready): ${message.line}'));
          continue;
        }
        try {
          current.stdin = message.line;
        } catch (error) {
          main.send(WorkerFailed('Could not write to Stockfish: $error', fatal: true));
        }

      case WorkerStopSearch():
        final current = engine;
        if (current != null && current.state.value == StockfishState.ready) {
          try {
            current.stdin = 'stop';
          } catch (_) {
            // The engine is already gone; the state listener reports it.
          }
        }

      case WorkerQuit():
        quitting = true;
        ready = false;
        try {
          // `Stockfish.dispose()` sends `quit`, waits for the engine to exit and
          // releases the native slot. This is the only shutdown path.
          await engine?.dispose();
        } catch (error) {
          main.send(WorkerLog('dispose error: $error'));
        }
        await subscription?.cancel();
        main.send(const WorkerExited(code: 0));
        receive.close();
        return;
    }
  }
}
