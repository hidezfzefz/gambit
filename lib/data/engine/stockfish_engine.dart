import 'dart:async';
import 'dart:collection';
import 'dart:isolate';

import '../../core/errors.dart';
import '../../core/utils/fen_validator.dart';
import '../../domain/engine/engine_types.dart';
import '../../domain/engine/uci_protocol.dart';
import 'engine_protocol.dart';
import 'engine_worker.dart';

/// Production chess engine backed by Stockfish 19 through `multistockfish`.
///
/// Design:
/// * Stockfish lives in its own worker isolate. The worker owns the native
///   handle, parses UCI output there, and guarantees `dispose()` (which sends
///   `quit`) on shutdown.
/// * All searches are serialised through a priority queue. Game moves pre-empt
///   live analysis; extra searches wait their turn.
/// * A watchdog catches silent hangs. A crashed or timed-out engine is torn
///   down and restarted with back-off while queued work waits.
/// * Every FEN passes through [FenValidator] and [UciCommand.position] before
///   any byte reaches the engine, because Stockfish 19 aborts on bad positions.
class StockfishEngineService implements ChessEngine {
  StockfishEngineService({
    this.flavor = 'light',
    this.nnuePath,
    EngineProfile? initialProfile,
    this.startupTimeout = const Duration(seconds: 15),
    this.maxRestartsPerWindow = 3,
    this.restartWindow = const Duration(minutes: 2),
  }) : _profile = initialProfile ?? const EngineProfile(threads: 1, hashMb: 32);

  /// `light` = Stockfish 19 with embedded small NNUE (fully offline default).
  /// `latest` = Stockfish 19 with an external NNUE file at [nnuePath].
  final String flavor;
  final String? nnuePath;
  final Duration startupTimeout;
  final int maxRestartsPerWindow;
  final Duration restartWindow;

  // ---- Public engine state -------------------------------------------------
  EngineStatus _status = EngineStatus.stopped;
  final StreamController<EngineStatus> _statusController = StreamController.broadcast();
  final List<String> _recentLog = [];
  bool _paused = false;
  bool _disposed = false;
  EngineProfile _profile;
  StrengthSetting _strength = const StrengthSetting.full();

  @override
  EngineStatus get status => _status;

  @override
  Stream<EngineStatus> get statusChanges => _statusController.stream;

  @override
  List<String> get recentLog => List.unmodifiable(_recentLog);

  @override
  bool get isPaused => _paused;

  @override
  EngineProfile get profile => _profile;

  @override
  StrengthSetting get strength => _strength;

  // ---- Worker handles ------------------------------------------------------
  Isolate? _isolate;
  SendPort? _toWorker;
  ReceivePort? _fromWorker;
  ReceivePort? _exitPort;
  ReceivePort? _errorPort;
  StreamSubscription<dynamic>? _mainSub;
  StreamSubscription<dynamic>? _exitSub;
  StreamSubscription<dynamic>? _errorSub;
  bool _workerRunning = false;
  bool _intentionalStop = false;
  Completer<void>? _startupReady;
  Completer<void>? _workerExitWaiter;

  // ---- Queue ---------------------------------------------------------------
  final List<_Job> _queue = [];
  _Job? _current;
  int _nextJobId = 1;
  int _nextSeq = 1;
  final LinkedHashMap<String, Object> _pendingOptions = LinkedHashMap();
  bool _pendingNewGame = false;

  // ---- Recovery ------------------------------------------------------------
  Future<void>? _startFuture;
  Future<void>? _disposeFuture;
  bool _restarting = false;
  Timer? _restartTimer;
  int _restartsThisWindow = 0;
  DateTime? _restartWindowStart;

  // ---- Public API ----------------------------------------------------------

  @override
  Future<void> start() {
    if (_disposed) {
      return Future.error(const EngineException('The engine has been disposed.', fatal: true));
    }
    if (_status.isUsable) return Future.value();
    final inFlight = _startFuture;
    if (inFlight != null) return inFlight;
    final future = _startFresh().whenComplete(() => _startFuture = null);
    _startFuture = future;
    return future;
  }

  Future<void> _startFresh() async {
    _restartTimer?.cancel();
    _restartTimer = null;
    _restarting = false;
    await _shutdownWorker(graceful: false);
    try {
      await _doStart();
      _restartsThisWindow = 0;
      _restartWindowStart = null;
    } catch (error) {
      await _shutdownWorker(graceful: false);
      _setStatus(EngineStatus.failed);
      rethrow;
    }
  }

  @override
  void applyProfile(EngineProfile profile) {
    _profile = profile;
    _queueOption('Threads', profile.threads);
    _queueOption('Hash', profile.hashMb);
    _queueOption('Move Overhead', profile.moveOverheadMs);
  }

  @override
  void setStrength(StrengthSetting strength) {
    _strength = strength;
    _queueOption('UCI_LimitStrength', !strength.fullStrength);
    if (!strength.fullStrength) {
      _queueOption('UCI_Elo', strength.clampedElo);
    }
  }

  @override
  void setOption(String name, Object value) {
    _queueOption(name, value);
  }

  @override
  void newGame() {
    _pendingNewGame = true;
  }

  void _queueOption(String name, Object value) {
    if (name.isEmpty || name.contains('\n') || name.contains('\r')) {
      throw ArgumentError.value(name, 'name', 'Invalid UCI option name');
    }
    _pendingOptions.remove(name);
    _pendingOptions[name] = value;
  }

  @override
  SearchSession search(SearchRequest request) {
    if (_disposed) {
      throw const EngineException('The engine has been disposed.', fatal: true);
    }

    // --- Safety boundary: validate everything BEFORE it can be queued -------
    final effective = request.clampedFor(_profile);
    final fenCheck = FenValidator.check(effective.fen);
    // Throws InvalidFenException; nothing has been sent to the engine.
    final position = fenCheck.requirePosition(effective.fen);
    final positionCommand = UciCommand.position(fen: position.fen, moves: effective.moves);
    final multiPv = effective.multiPv.clamp(1, 8);
    final limits = effective.limits;
    final goCommand = UciCommand.go(
      depth: limits.depth,
      movetimeMs: limits.movetimeMs,
      nodes: limits.nodes,
      mate: limits.mate,
      infinite: limits.infinite,
    );

    final job = _Job(
      id: _nextJobId++,
      seq: _nextSeq++,
      request: effective.copyWith(multiPv: multiPv),
      positionCommand: positionCommand,
      goCommand: goCommand,
    );
    _enqueue(job);

    return SearchSession(
      id: job.id,
      request: job.request,
      result: job.completer.future,
      progress: job.progress.stream,
      cancel: () => _cancelJob(job),
    );
  }

  @override
  Future<void> stop() async {
    final job = _current;
    if (job == null) return;
    _cancelJob(job);
    try {
      await job.completer.future.timeout(const Duration(seconds: 5));
    } catch (_) {
      // The cancellation fallback handles a silent engine.
    }
  }

  @override
  void pause() {
    _paused = true;
    final job = _current;
    // Let a move that is being computed for the game finish; only analysis is
    // expendable when the app goes to the background.
    if (job != null && job.request.priority < SearchPriority.game && !job.cancelRequested) {
      _cancelJob(job, reason: 'paused');
    }
  }

  @override
  void resume() {
    if (_paused) {
      _paused = false;
      _pump();
    }
  }

  @override
  Future<void> restart() async {
    if (_disposed) return;
    _restartTimer?.cancel();
    _restartTimer = null;
    _restarting = true;
    _failJobs(_queue.toList(), 'Engine restarting');
    _queue.clear();
    final current = _current;
    if (current != null) {
      _current = null;
      _finishJob(current, _snapshot(current, complete: false, cancelled: true, error: 'Engine restarting'));
    }
    try {
      await _shutdownWorker(graceful: true);
      await _doStart();
      _restarting = false;
      _restartsThisWindow = 0;
      _restartWindowStart = null;
      _pump();
    } catch (error) {
      _restarting = false;
      _setStatus(EngineStatus.failed);
      rethrow;
    }
  }

  @override
  Future<void> dispose() {
    return _disposeFuture ??= _doDispose();
  }

  Future<void> _doDispose() async {
    if (_disposed) return;
    _disposed = true;
    _paused = true;
    _restartTimer?.cancel();
    _restartTimer = null;
    _restarting = false;

    final current = _current;
    _current = null;
    if (current != null) {
      _finishJob(current, _snapshot(current, complete: false, cancelled: true, error: 'Engine disposed'));
    }
    final pending = _queue.toList();
    _queue.clear();
    _failJobs(pending, 'Engine disposed');

    // Graceful path: WorkerQuit makes the worker call Stockfish.dispose(),
    // which sends `quit` and waits for the native engine to leave.
    await _shutdownWorker(graceful: true);
    _setStatus(EngineStatus.disposed);
    await _statusController.close();
  }

  // ---- Startup -------------------------------------------------------------

  Future<void> _doStart() async {
    if (_disposed) throw const EngineException('Engine disposed.', fatal: true);
    _setStatus(EngineStatus.starting);
    _intentionalStop = false;

    final fromWorker = ReceivePort('gambit-engine-events');
    final exitPort = ReceivePort('gambit-engine-exit');
    final errorPort = ReceivePort('gambit-engine-error');
    final startup = Completer<void>();
    _startupReady = startup;

    final Isolate isolate;
    try {
      isolate = await Isolate.spawn<WorkerInit>(
        engineWorkerEntry,
        WorkerInit(fromWorker.sendPort),
        onExit: exitPort.sendPort,
        onError: errorPort.sendPort,
        errorsAreFatal: true,
        debugName: 'gambit-engine',
      );
    } catch (error) {
      fromWorker.close();
      exitPort.close();
      errorPort.close();
      _startupReady = null;
      rethrow;
    }

    if (_disposed) {
      isolate.kill(priority: Isolate.immediate);
      fromWorker.close();
      exitPort.close();
      errorPort.close();
      _startupReady = null;
      throw const EngineException('Engine was disposed during startup.');
    }

    _isolate = isolate;
    _fromWorker = fromWorker;
    _exitPort = exitPort;
    _errorPort = errorPort;

    _mainSub = fromWorker.listen((message) {
      if (message is WorkerEvent) _handleEvent(message);
    });
    _exitSub = exitPort.listen((message) {
      if (_intentionalStop || _disposed) return;
      _handleWorkerLoss('Engine isolate exited ($message).');
    });
    _errorSub = errorPort.listen((message) {
      if (_intentionalStop || _disposed) return;
      _handleWorkerLoss('Engine isolate error: $message');
    });

    // The worker sends its command port first; _handleEvent(WorkerPort) then
    // sends WorkerStart. Wait for WorkerReady or a failure.
    try {
      await startup.future.timeout(startupTimeout);
    } on TimeoutException {
      throw EngineException('Stockfish did not start within ${startupTimeout.inSeconds}s.', fatal: true);
    } catch (error) {
      if (error is EngineException) rethrow;
      throw EngineException('Stockfish failed to start: $error', fatal: true);
    } finally {
      if (identical(_startupReady, startup)) _startupReady = null;
    }

    if (_disposed) throw const EngineException('Engine was disposed during startup.');

    _workerRunning = true;
    // Device tuning and strength are queued and flushed before the first search.
    _queueOption('Threads', _profile.threads);
    _queueOption('Hash', _profile.hashMb);
    _queueOption('Move Overhead', _profile.moveOverheadMs);
    _queueOption('Ponder', false);
    _queueOption('UCI_LimitStrength', !_strength.fullStrength);
    if (!_strength.fullStrength) _queueOption('UCI_Elo', _strength.clampedElo);
    _pendingNewGame = true;
    _log('engine ready (${flavor == 'light' ? 'Stockfish 19 · embedded NNUE' : 'Stockfish 19 · $flavor'})');
    _setStatus(EngineStatus.ready);
    _pump();
  }

  // ---- Worker events -------------------------------------------------------

  void _handleEvent(WorkerEvent event) {
    switch (event) {
      case WorkerPort(:final port):
        _toWorker = port;
        port.send(WorkerStart(flavor: flavor, nnuePath: nnuePath));
      case WorkerReady():
        final startup = _startupReady;
        if (startup != null && !startup.isCompleted) startup.complete();
      case WorkerInfo(:final info):
        _onInfo(info);
      case WorkerBestMove(:final best):
        _onBestMove(best);
      case WorkerReadyOk():
        // Only used for diagnostics; commands are ordered by the engine.
        _log('readyok');
      case WorkerOption(:final option):
        _log('option ${option.name} (${option.type})');
      case WorkerLog(:final line):
        _log(line);
      case WorkerFailed(:final message):
        final startup = _startupReady;
        if (startup != null && !startup.isCompleted) {
          startup.completeError(EngineException(message, fatal: true));
        } else {
          _handleWorkerLoss(message);
        }
      case WorkerExited(:final code):
        final waiter = _workerExitWaiter;
        if (waiter != null && !waiter.isCompleted) waiter.complete();
        final startup = _startupReady;
        if (startup != null && !startup.isCompleted) {
          startup.completeError(EngineException('Engine exited during startup (code $code).', fatal: true));
          return;
        }
        if (!_intentionalStop && !_disposed) {
          _handleWorkerLoss('Stockfish exited unexpectedly (code $code).');
        }
    }
  }

  void _onInfo(UciInfo info) {
    final job = _current;
    if (job == null) return;
    if (!info.isPvLine) return;
    final score = info.score!;
    final index = info.multipv ?? 1;
    if (index < 1 || index > job.request.multiPv) return;
    final line = PvLine(
      multipv: index,
      depth: info.depth ?? 0,
      cp: score.cp,
      mate: score.mate,
      pv: info.pv,
      lowerbound: score.lowerbound,
      upperbound: score.upperbound,
    );
    final existing = job.lines[index];
    if (existing == null || line.depth >= existing.depth) {
      job.lines[index] = line;
    }
    if ((info.depth ?? 0) > job.depth) job.depth = info.depth!;
    if ((info.nodes ?? 0) > job.nodes) job.nodes = info.nodes!;
    job.lastOutputAt = DateTime.now();
    _emitProgress(job);
  }

  void _emitProgress(_Job job) {
    if (job.completer.isCompleted || job.progress.isClosed || !job.progress.hasListener) return;
    job.progress.add(_snapshot(job, complete: false, cancelled: job.cancelRequested));
  }

  void _onBestMove(UciBestMove best) {
    final job = _current;
    if (job == null) {
      _log('ignored stray bestmove ${best.move}');
      return;
    }
    _current = null;
    final cancelled = job.cancelRequested || job.preempted;
    final result = _snapshot(
      job,
      complete: !cancelled,
      cancelled: cancelled,
      bestMoveUci: best.move ?? (job.lines.isEmpty ? null : job.lines.values.first.firstMove),
    );
    _finishJob(job, result);
    _pump();
  }

  void _finishJob(_Job job, SearchResult result) {
    job.watchdog?.cancel();
    job.cancelFallback?.cancel();
    if (!job.progress.isClosed) {
      if (job.progress.hasListener && !job.completer.isCompleted) {
        try {
          job.progress.add(result);
        } catch (_) {
          // Listener went away; the result future still completes below.
        }
      }
      job.progress.close();
    }
    if (!job.completer.isCompleted) job.completer.complete(result);
  }

  SearchResult _snapshot(
    _Job job, {
    required bool complete,
    bool cancelled = false,
    String? bestMoveUci,
    String? error,
  }) {
    final lines = job.lines.values.toList()..sort((a, b) => a.multipv.compareTo(b.multipv));
    final best = bestMoveUci ?? (lines.isNotEmpty ? lines.first.firstMove : null);
    final finalLines = (lines.isEmpty && best != null)
        ? <PvLine>[PvLine(multipv: 1, depth: job.depth, pv: [best])]
        : lines;
    final wasCancelled = cancelled || job.cancelRequested;
    return SearchResult(
      request: job.request,
      lines: List.unmodifiable(finalLines),
      bestMoveUci: best,
      cancelled: wasCancelled,
      complete: complete && !wasCancelled,
      error: error ?? job.error,
      depth: job.depth,
      nodes: job.nodes,
      elapsed: DateTime.now().difference(job.startedAt),
    );
  }

  // ---- Queue ---------------------------------------------------------------

  void _enqueue(_Job job) {
    _queue.add(job);
    _queue.sort((a, b) {
      final byPriority = b.request.priority.compareTo(a.request.priority);
      if (byPriority != 0) return byPriority;
      return a.seq.compareTo(b.seq);
    });
    if (_status == EngineStatus.stopped) {
      unawaited(start().catchError((Object error) {
        _log('auto-start failed: $error');
      }));
    } else if (_status == EngineStatus.failed && !_restarting && _restartTimer == null) {
      _scheduleRestart();
    }
    _pump();
  }

  void _pump() {
    if (_disposed || _paused || _restarting) return;
    if (!_workerRunning || _toWorker == null) return;
    if (!_status.isUsable) return;

    final current = _current;
    if (current != null) {
      // Higher-priority work pre-empts the current search.
      if (!current.cancelRequested && _queue.isNotEmpty && _queue.first.request.priority > current.request.priority) {
        current.preempted = true;
        _sendStopFor(current, reason: 'preempted');
      }
      return;
    }

    if (_queue.isEmpty) {
      if (_status == EngineStatus.searching) _setStatus(EngineStatus.ready);
      return;
    }

    final job = _queue.removeAt(0);
    if (job.completer.isCompleted || job.cancelRequested) {
      _pump();
      return;
    }

    _current = job;
    job.started = true;
    job.startedAt = DateTime.now();
    _setStatus(EngineStatus.searching);

    if (_pendingNewGame) {
      _send(UciCommand.uciNewGame());
      // Give the engine a clean sync point so a new game never inherits a
      // half-finished search state.
      _send(UciCommand.isReady());
      _pendingNewGame = false;
    }
    for (final entry in _pendingOptions.entries) {
      _send(UciCommand.setOption(entry.key, entry.value));
    }
    _pendingOptions.clear();
    _send(UciCommand.setOption('MultiPV', job.request.multiPv));
    _send(job.positionCommand);
    _send(job.goCommand);

    final maxDuration = job.request.expectedMaxDuration;
    if (maxDuration != null) {
      job.watchdog = Timer(maxDuration, () => _onWatchdog(job));
    }
  }

  void _cancelJob(_Job job, {String reason = 'cancelled'}) {
    if (job.completer.isCompleted) return;
    if (_current != job) {
      // Still queued: cancel immediately, nothing was sent.
      _queue.remove(job);
      job.cancelRequested = true;
      _finishJob(job, _snapshot(job, complete: false, cancelled: true, error: reason == 'cancelled' ? null : reason));
      return;
    }
    if (job.cancelRequested) return;
    job.cancelRequested = true;
    job.cancelReason = reason;
    _sendStopFor(job, reason: reason);
  }

  void _sendStopFor(_Job job, {required String reason}) {
    _send(UciCommand.stop());
    job.watchdog?.cancel();
    // If the engine does not acknowledge `stop`, recover rather than hang.
    job.cancelFallback?.cancel();
    job.cancelFallback = Timer(const Duration(seconds: 4), () {
      if (!identical(_current, job)) return;
      _current = null;
      job.error = 'Engine did not respond to stop ($reason).';
      _finishJob(job, _snapshot(job, complete: false, cancelled: true, error: job.error));
      _handleWorkerLoss('Engine stopped responding during a search.');
    });
  }

  void _onWatchdog(_Job job) {
    if (!identical(_current, job)) return;
    _current = null;
    job.error = 'Search exceeded its watchdog limit.';
    _log('watchdog fired after ${job.request.expectedMaxDuration} for ${job.request.tag}');
    _finishJob(job, _snapshot(job, complete: false, cancelled: false, error: job.error));
    _handleWorkerLoss('Search timed out; the engine was restarted.');
  }

  void _failJobs(Iterable<_Job> jobs, String error) {
    for (final job in jobs) {
      if (job.completer.isCompleted) continue;
      _finishJob(job, _snapshot(job, complete: false, cancelled: true, error: error));
    }
  }

  // ---- Failure recovery ----------------------------------------------------

  void _handleWorkerLoss(String message) {
    if (_disposed || _intentionalStop) return;
    _log('worker lost: $message');
    final startup = _startupReady;
    if (startup != null && !startup.isCompleted) {
      startup.completeError(EngineException(message, fatal: true));
      return;
    }
    final job = _current;
    _current = null;
    if (job != null) {
      job.error ??= message;
      _finishJob(job, _snapshot(job, complete: false, cancelled: job.cancelRequested, error: job.error));
    }
    _workerRunning = false;
    _setStatus(EngineStatus.failed);
    if (_restarting) return;
    _scheduleRestart();
  }

  void _scheduleRestart() {
    if (_disposed || _restarting || _restartTimer != null) return;
    final now = DateTime.now();
    final windowStart = _restartWindowStart;
    if (windowStart == null || now.difference(windowStart) > restartWindow) {
      _restartWindowStart = now;
      _restartsThisWindow = 0;
    }
    if (_restartsThisWindow >= maxRestartsPerWindow) {
      _log('restart limit reached; giving up until the user retries');
      _failJobs(
        _queue.toList(),
        'Stockfish stopped and could not be restarted automatically. Retry from Settings → Engine.',
      );
      _queue.clear();
      _setStatus(EngineStatus.failed);
      return;
    }
    _restartsThisWindow++;
    final delay = Duration(milliseconds: 300 * _restartsThisWindow);
    _log('restarting engine in ${delay.inMilliseconds}ms (attempt $_restartsThisWindow)');
    _restartTimer = Timer(delay, _runRestart);
  }

  Future<void> _runRestart() async {
    _restartTimer = null;
    if (_disposed) return;
    _restarting = true;
    await _shutdownWorker(graceful: false);
    if (_disposed) {
      _restarting = false;
      return;
    }
    try {
      await _doStart();
      _restarting = false;
      if (_status.isUsable && _workerRunning) {
        _pump();
      } else {
        _setStatus(EngineStatus.failed);
        _scheduleRestart();
      }
    } catch (error) {
      _log('restart failed: $error');
      _restarting = false;
      _setStatus(EngineStatus.failed);
      _scheduleRestart();
    }
  }

  // ---- Low level -----------------------------------------------------------

  void _send(String line) {
    final port = _toWorker;
    if (port == null) {
      _log('no worker port; dropped: $line');
      return;
    }
    port.send(WorkerSend(line));
  }

  Future<void> _shutdownWorker({required bool graceful}) async {
    final isolate = _isolate;
    final port = _toWorker;
    final wasRunning = _workerRunning;
    _isolate = null;
    _toWorker = null;
    _workerRunning = false;
    _intentionalStop = true;

    if (isolate != null) {
      if (graceful && port != null && wasRunning) {
        final waiter = Completer<void>();
        _workerExitWaiter = waiter;
        port.send(const WorkerQuit());
        try {
          await waiter.future.timeout(const Duration(seconds: 7));
        } on TimeoutException {
          _log('worker did not confirm quit in time; killing isolate');
        }
        _workerExitWaiter = null;
      }
      isolate.kill(priority: Isolate.immediate);
    }

    await _mainSub?.cancel();
    await _exitSub?.cancel();
    await _errorSub?.cancel();
    _mainSub = null;
    _exitSub = null;
    _errorSub = null;
    _fromWorker?.close();
    _exitPort?.close();
    _errorPort?.close();
    _fromWorker = null;
    _exitPort = null;
    _errorPort = null;

    final startup = _startupReady;
    _startupReady = null;
    if (startup != null && !startup.isCompleted) {
      startup.completeError(const EngineException('Engine was shut down during startup.'));
    }
  }

  void _setStatus(EngineStatus next) {
    if (_status == next) return;
    _status = next;
    if (!_statusController.isClosed) _statusController.add(next);
  }

  void _log(String line) {
    if (line.isEmpty) return;
    _recentLog.add(line.length > 300 ? '${line.substring(0, 297)}...' : line);
    if (_recentLog.length > 80) _recentLog.removeAt(0);
  }
}

class _Job {
  _Job({
    required this.id,
    required this.seq,
    required this.request,
    required this.positionCommand,
    required this.goCommand,
  });

  final int id;
  final int seq;
  final SearchRequest request;
  final String positionCommand;
  final String goCommand;
  final StreamController<SearchResult> progress = StreamController.broadcast();
  final Completer<SearchResult> completer = Completer();
  final Map<int, PvLine> lines = {};

  int depth = 0;
  int nodes = 0;
  bool started = false;
  bool cancelRequested = false;
  bool preempted = false;
  String? cancelReason;
  String? error;
  DateTime startedAt = DateTime.now();
  DateTime lastOutputAt = DateTime.now();
  Timer? watchdog;
  Timer? cancelFallback;
}
