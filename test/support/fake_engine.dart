import 'dart:async';

import 'package:gambit/domain/engine/engine_types.dart';

/// Test double for [ChessEngine].
///
/// By default every search is answered by [responder]. When [pendingResults]
/// is true, searches stay pending until [SearchSession.cancel] is called (used
/// to test cancellation).
class FakeChessEngine implements ChessEngine {
  FakeChessEngine({
    required this.responder,
    this.pendingResults = false,
  });

  SearchResult Function(SearchRequest request) responder;
  final bool pendingResults;

  final List<SearchRequest> requests = [];
  final List<SearchSession> sessions = [];
  final StreamController<EngineStatus> _statusController = StreamController.broadcast();
  int _nextId = 1;
  EngineStatus _status = EngineStatus.ready;
  EngineProfile _profile = EngineProfile.forDevice(cpuCount: 4);
  StrengthSetting _strength = const StrengthSetting.full();
  bool _paused = false;
  bool _disposed = false;
  int applyProfileCalls = 0;
  int newGameCalls = 0;
  final List<(String, Object)> options = [];
  int stopCalls = 0;

  @override
  EngineStatus get status => _status;

  @override
  Stream<EngineStatus> get statusChanges => _statusController.stream;

  @override
  List<String> get recentLog => const ['fake engine'];

  @override
  bool get isPaused => _paused;

  @override
  EngineProfile get profile => _profile;

  @override
  StrengthSetting get strength => _strength;

  @override
  Future<void> start() async {
    _disposed = false;
    _status = EngineStatus.ready;
  }

  @override
  void applyProfile(EngineProfile profile) {
    _profile = profile;
    applyProfileCalls++;
  }

  @override
  void setStrength(StrengthSetting strength) {
    _strength = strength;
  }

  @override
  void newGame() {
    newGameCalls++;
  }

  @override
  void setOption(String name, Object value) {
    options.add((name, value));
  }

  @override
  SearchSession search(SearchRequest request) {
    if (_disposed) throw StateError('Fake engine disposed');
    requests.add(request);
    final completer = Completer<SearchResult>();
    late final SearchSession session;
    final id = _nextId++;
    var cancelled = false;

    void cancel() {
      if (cancelled) return;
      cancelled = true;
      if (!completer.isCompleted) {
        final partial = responder(request);
        completer.complete(partial.asCancelled());
      }
    }

    if (pendingResults) {
      session = SearchSession(
        id: id,
        request: request,
        result: completer.future,
        progress: const Stream<SearchResult>.empty(),
        cancel: cancel,
      );
    } else {
      final result = responder(request);
      completer.complete(result);
      session = SearchSession(
        id: id,
        request: request,
        result: completer.future,
        progress: const Stream<SearchResult>.empty(),
        cancel: cancel,
      );
    }
    sessions.add(session);
    return session;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  void pause() {
    _paused = true;
  }

  @override
  void resume() {
    _paused = false;
  }

  @override
  Future<void> restart() async {}

  @override
  Future<void> dispose() async {
    _disposed = true;
    _status = EngineStatus.disposed;
    await _statusController.close();
  }
}

/// Builds a completed [SearchResult] with a single PV line.
SearchResult searchResult({
  required SearchRequest request,
  int cp = 0,
  int? mate,
  String? bestMoveUci,
  List<String>? pv,
  int depth = 12,
  bool complete = true,
  String? error,
}) {
  final line = PvLine(
    multipv: 1,
    depth: depth,
    cp: mate == null ? cp : null,
    mate: mate,
    pv: pv ?? [?bestMoveUci],
  );
  return SearchResult(
    request: request,
    lines: [line],
    bestMoveUci: bestMoveUci ?? (pv != null && pv.isNotEmpty ? pv.first : null),
    complete: complete,
    error: error,
    depth: depth,
  );
}

/// A result with no PV lines and no error (what Stockfish sends for mate or
/// stalemate: `bestmove (none)` with only informational lines).
SearchResult emptySearchResult(SearchRequest request) => SearchResult(
      request: request,
      lines: const [],
      complete: true,
    );
