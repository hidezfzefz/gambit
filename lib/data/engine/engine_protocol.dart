import 'dart:isolate';

import '../../domain/engine/uci_protocol.dart';

/// Messages sent from the main isolate to the engine worker isolate.
sealed class WorkerCommand {
  const WorkerCommand();
}

/// Starts Stockfish inside the worker. `flavor` is `light` (Stockfish 19 with
/// embedded small NNUE, fully offline), `latest` (Stockfish 19 with an external
/// NNUE file) or `variant` (Fairy-Stockfish, not used for standard chess).
final class WorkerStart extends WorkerCommand {
  const WorkerStart({this.flavor = 'light', this.nnuePath});
  final String flavor;
  final String? nnuePath;
}

/// Sends one UCI command line to the engine.
final class WorkerSend extends WorkerCommand {
  const WorkerSend(this.line);
  final String line;
}

/// Sends `stop` (safe to call when no search is running).
final class WorkerStopSearch extends WorkerCommand {
  const WorkerStopSearch();
}

/// Sends `quit` through `dispose()` and terminates the worker.
final class WorkerQuit extends WorkerCommand {
  const WorkerQuit();
}

/// Messages sent from the engine worker back to the main isolate.
sealed class WorkerEvent {
  const WorkerEvent();
}

/// First message: the port the worker listens on.
final class WorkerPort extends WorkerEvent {
  const WorkerPort(this.port);
  final SendPort port;
}

final class WorkerReady extends WorkerEvent {
  const WorkerReady();
}

final class WorkerInfo extends WorkerEvent {
  const WorkerInfo(this.info);
  final UciInfo info;
}

final class WorkerBestMove extends WorkerEvent {
  const WorkerBestMove(this.best);
  final UciBestMove best;
}

final class WorkerReadyOk extends WorkerEvent {
  const WorkerReadyOk();
}

final class WorkerOption extends WorkerEvent {
  const WorkerOption(this.option);
  final UciOption option;
}

final class WorkerLog extends WorkerEvent {
  const WorkerLog(this.line);
  final String line;
}

final class WorkerFailed extends WorkerEvent {
  const WorkerFailed(this.message, {this.fatal = true});
  final String message;
  final bool fatal;
}

final class WorkerExited extends WorkerEvent {
  const WorkerExited({this.code});
  final int? code;
}

/// Arguments passed to [engineWorkerMain] via `Isolate.spawn`.
class WorkerInit {
  const WorkerInit(this.toMain);
  final SendPort toMain;
}
