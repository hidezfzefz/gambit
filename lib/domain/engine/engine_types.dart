import 'package:dartchess/dartchess.dart';

import 'evaluation.dart';

/// Lifecycle of the chess engine.
enum EngineStatus {
  stopped,
  starting,
  ready,
  searching,
  failed,
  disposed;

  bool get isUsable => this == EngineStatus.ready || this == EngineStatus.searching;
}

/// Priority of a search request. Higher priority work pre-empts lower priority
/// work (for example a bot move pre-empts the live eval bar).
abstract final class SearchPriority {
  static const int analysis = 0;
  static const int evalBar = 1;
  static const int review = 5;
  static const int hint = 8;
  static const int game = 10;
}

/// Strength configuration shown to the user and sent to Stockfish.
class StrengthSetting {
  const StrengthSetting({required this.fullStrength, required this.elo});

  const StrengthSetting.full() : fullStrength = true, elo = maxElo;
  const StrengthSetting.elo(this.elo) : fullStrength = false;

  static const int minElo = 1320;
  static const int maxElo = 3190;

  final bool fullStrength;

  /// UCI_Elo when [fullStrength] is false. Always within [minElo]..[maxElo].
  final int elo;

  int get clampedElo => elo.clamp(minElo, maxElo);

  String get label => fullStrength ? 'Full strength' : '${clampedElo.clamp(minElo, maxElo)} Elo';

  StrengthSetting copyWith({bool? fullStrength, int? elo}) => StrengthSetting(
        fullStrength: fullStrength ?? this.fullStrength,
        elo: (elo ?? this.elo).clamp(minElo, maxElo),
      );

  @override
  bool operator ==(Object other) =>
      other is StrengthSetting && other.fullStrength == fullStrength && other.elo == clampedElo;

  @override
  int get hashCode => Object.hash(fullStrength, clampedElo);
}

/// Device-dependent engine limits. Computed once at startup from the CPU count
/// and user preferences, and re-applied when settings change.
class EngineProfile {
  const EngineProfile({
    required this.threads,
    required this.hashMb,
    this.batterySaver = false,
    this.batteryMovetimeCapMs = 250,
    this.batteryDepthCap = 12,
    this.moveOverheadMs = 30,
  });

  final int threads;
  final int hashMb;
  final bool batterySaver;
  final int batteryMovetimeCapMs;
  final int batteryDepthCap;

  /// Safety margin added to the bot's clock-derived think time.
  final int moveOverheadMs;

  static const int minThreads = 1;
  static const int maxThreads = 8;
  static const int minHashMb = 16;
  static const int maxHashMb = 1024;

  /// Picks sensible defaults for a phone.
  ///
  /// Stockfish gains little from more than 4 threads on mobile while thermal
  /// throttling hurts the whole game, so the thread count stays modest. Hash is
  /// scaled with the core count as a proxy for device class. Users can override
  /// either value in Settings.
  factory EngineProfile.forDevice({
    required int cpuCount,
    bool batterySaver = false,
    int? overrideThreads,
    int? overrideHashMb,
  }) {
    final cores = cpuCount.clamp(1, 16);
    final autoThreads = batterySaver ? 1 : (cores <= 2 ? 1 : (cores <= 4 ? 2 : (cores <= 6 ? 3 : 4)));
    final autoHash = batterySaver ? 16 : (cores <= 2 ? 32 : (cores <= 4 ? 64 : (cores <= 6 ? 96 : 128)));
    return EngineProfile(
      threads: (overrideThreads ?? autoThreads).clamp(minThreads, maxThreads),
      hashMb: (overrideHashMb ?? autoHash).clamp(minHashMb, maxHashMb),
      batterySaver: batterySaver,
    );
  }

  EngineProfile copyWith({
    int? threads,
    int? hashMb,
    bool? batterySaver,
  }) =>
      EngineProfile(
        threads: (threads ?? this.threads).clamp(minThreads, maxThreads),
        hashMb: (hashMb ?? this.hashMb).clamp(minHashMb, maxHashMb),
        batterySaver: batterySaver ?? this.batterySaver,
        batteryMovetimeCapMs: batteryMovetimeCapMs,
        batteryDepthCap: batteryDepthCap,
        moveOverheadMs: moveOverheadMs,
      );

  Map<String, Object> get uciOptions => {
        'Threads': threads,
        'Hash': hashMb,
        'Ponder': false,
        'UCI_AnalyseMode': true,
        'Move Overhead': moveOverheadMs,
      };
}

/// How a search should be limited.
class SearchLimits {
  const SearchLimits({this.depth, this.movetimeMs, this.nodes, this.mate, this.infinite = false});

  const SearchLimits.depth(this.depth)
      : movetimeMs = null,
        nodes = null,
        mate = null,
        infinite = false;

  const SearchLimits.movetime(this.movetimeMs)
      : depth = null,
        nodes = null,
        mate = null,
        infinite = false;

  const SearchLimits.nodes(this.nodes)
      : depth = null,
        movetimeMs = null,
        mate = null,
        infinite = false;

  const SearchLimits.infinite()
      : depth = null,
        movetimeMs = null,
        nodes = null,
        mate = null,
        infinite = true;

  final int? depth;
  final int? movetimeMs;
  final int? nodes;
  final int? mate;
  final bool infinite;

  bool get hasLimit => infinite || depth != null || movetimeMs != null || nodes != null || mate != null;

  SearchLimits copyWith({int? depth, int? movetimeMs, int? nodes, int? mate}) => SearchLimits(
        depth: depth ?? this.depth,
        movetimeMs: movetimeMs ?? this.movetimeMs,
        nodes: nodes ?? this.nodes,
        mate: mate ?? this.mate,
        infinite: infinite,
      );

  String get label {
    if (infinite) return 'infinite';
    if (movetimeMs != null) return '${movetimeMs}ms';
    if (depth != null) return 'depth $depth';
    if (nodes != null) return 'nodes $nodes';
    if (mate != null) return 'mate $mate';
    return 'none';
  }
}

/// One engine search request.
class SearchRequest {
  const SearchRequest({
    required this.fen,
    this.moves = const [],
    this.multiPv = 1,
    required this.limits,
    this.priority = SearchPriority.analysis,
    this.tag = 'analysis',
  });

  /// FEN of the starting position. Validated again by the engine layer.
  final String fen;

  /// Moves from [fen] in engine UCI (castling as king destination), applied
  /// before searching.
  final List<String> moves;
  final int multiPv;
  final SearchLimits limits;
  final int priority;
  final String tag;

  bool get whiteToMove {
    final parts = fen.trim().split(RegExp(r'\s+'));
    return parts.length < 2 || parts[1] == 'w';
  }

  SearchRequest copyWith({
    String? fen,
    List<String>? moves,
    int? multiPv,
    SearchLimits? limits,
    int? priority,
    String? tag,
  }) =>
      SearchRequest(
        fen: fen ?? this.fen,
        moves: moves ?? this.moves,
        multiPv: multiPv ?? this.multiPv,
        limits: limits ?? this.limits,
        priority: priority ?? this.priority,
        tag: tag ?? this.tag,
      );

  /// Applies battery-saver caps without changing the intent of the search.
  SearchRequest clampedFor(EngineProfile profile) {
    if (!profile.batterySaver) return this;
    final l = limits;
    if (l.movetimeMs != null && l.movetimeMs! > profile.batteryMovetimeCapMs) {
      return copyWith(limits: SearchLimits(movetimeMs: profile.batteryMovetimeCapMs));
    }
    if (l.depth != null && l.depth! > profile.batteryDepthCap) {
      return copyWith(limits: SearchLimits(depth: profile.batteryDepthCap));
    }
    if (l.nodes != null && l.nodes! > 400000) {
      return copyWith(limits: const SearchLimits(nodes: 400000));
    }
    if (!l.hasLimit) {
      return copyWith(limits: SearchLimits(movetimeMs: profile.batteryMovetimeCapMs));
    }
    return this;
  }

  /// Estimated upper bound on how long this search should take, used by the
  /// watchdog. `null` means no sensible bound (infinite analysis).
  Duration? get expectedMaxDuration {
    if (limits.infinite) return null;
    if (limits.movetimeMs != null) {
      return Duration(milliseconds: limits.movetimeMs! + 5000);
    }
    if (limits.nodes != null) {
      // Very rough: 200k nodes/s on a slow phone: 1s per 150k nodes + slack.
      final seconds = (limits.nodes! / 120000).ceil() + 10;
      return Duration(seconds: seconds.clamp(10, 120));
    }
    // Depth-limited searches vary wildly with position; be generous.
    final depth = limits.depth ?? 18;
    return Duration(seconds: (depth * 3 + 15).clamp(20, 180));
  }
}

/// One MultiPV line reported by the engine.
class PvLine {
  const PvLine({
    required this.multipv,
    required this.depth,
    this.cp,
    this.mate,
    required this.pv,
    this.lowerbound = false,
    this.upperbound = false,
  });

  final int multipv;
  final int depth;
  final int? cp;
  final int? mate;
  final List<String> pv;
  final bool lowerbound;
  final bool upperbound;

  bool get isMate => mate != null;

  UciScore get score => UciScore(cp: cp, mate: mate, lowerbound: lowerbound, upperbound: upperbound);

  Eval evalWhite(bool whiteToMove) => Eval.fromUci(score, whiteToMove: whiteToMove);

  /// First move of the line in engine UCI.
  String? get firstMove => pv.isEmpty ? null : pv.first;
}

/// Result (or progress snapshot) of a search.
class SearchResult {
  const SearchResult({
    required this.request,
    required this.lines,
    this.bestMoveUci,
    this.cancelled = false,
    this.complete = false,
    this.error,
    this.depth = 0,
    this.nodes = 0,
    this.elapsed = Duration.zero,
  });

  final SearchRequest request;

  /// MultiPV lines sorted by multipv index (best first).
  final List<PvLine> lines;

  /// Best move in engine UCI (`e1g1` castling format), when known.
  final String? bestMoveUci;
  final bool cancelled;
  final bool complete;
  final String? error;
  final int depth;
  final int nodes;
  final Duration elapsed;

  bool get hasEval => lines.isNotEmpty && (lines.first.cp != null || lines.first.mate != null);

  PvLine? get best => lines.isEmpty ? null : lines.first;

  /// White-POV evaluation of the best line.
  Eval get eval {
    final b = best;
    if (b == null) return Eval.zero;
    return b.evalWhite(request.whiteToMove);
  }

  /// Engine-line evaluation for line [index], White POV.
  Eval evalForLine(int index) {
    if (index < 0 || index >= lines.length) return Eval.zero;
    return lines[index].evalWhite(request.whiteToMove);
  }

  /// First move of the best line as a legal `dartchess` move, if the caller
  /// supplies the position to validate against.
  Move? bestMove(Position position) {
    final uci = bestMoveUci ?? best?.firstMove;
    if (uci == null) return null;
    return _parseEngineMove(position, uci);
  }

  static Move? _parseEngineMove(Position position, String uci) {
    final parsed = Move.parse(uci);
    if (parsed is NormalMove) {
      final piece = position.board.pieceAt(parsed.from);
      if (piece != null && piece.role == Role.king && (parsed.to - parsed.from).abs() == 2) {
        final side = parsed.to > parsed.from ? CastlingSide.king : CastlingSide.queen;
        final rook = position.castles.rookOf(position.turn, side);
        if (rook != null) {
          final castled = NormalMove(from: parsed.from, to: rook);
          if (position.isLegal(castled)) return castled;
        }
      }
    }
    return parsed != null && position.isLegal(parsed) ? parsed : null;
  }

  SearchResult asCancelled() => SearchResult(
        request: request,
        lines: lines,
        bestMoveUci: bestMoveUci,
        cancelled: true,
        complete: false,
        depth: depth,
        nodes: nodes,
        elapsed: elapsed,
      );

  SearchResult copyWith({
    List<PvLine>? lines,
    String? bestMoveUci,
    bool? cancelled,
    bool? complete,
    String? error,
    int? depth,
    int? nodes,
    Duration? elapsed,
  }) =>
      SearchResult(
        request: request,
        lines: lines ?? this.lines,
        bestMoveUci: bestMoveUci ?? this.bestMoveUci,
        cancelled: cancelled ?? this.cancelled,
        complete: complete ?? this.complete,
        error: error ?? this.error,
        depth: depth ?? this.depth,
        nodes: nodes ?? this.nodes,
        elapsed: elapsed ?? this.elapsed,
      );
}

/// A running search. Listen to [progress] for live updates, await [result]
/// for the final answer, or call [cancel] to stop it.
class SearchSession {
  SearchSession({
    required this.id,
    required this.request,
    required this.result,
    required this.progress,
    required this.cancel,
  });

  final int id;
  final SearchRequest request;
  final Future<SearchResult> result;
  final Stream<SearchResult> progress;
  final void Function() cancel;
}

/// The engine as seen by the rest of the app.
abstract interface class ChessEngine {
  EngineStatus get status;

  /// Broadcast stream of status transitions.
  Stream<EngineStatus> get statusChanges;

  /// Recent engine log lines, useful for diagnostics after a crash.
  List<String> get recentLog;

  bool get isPaused;

  Future<void> start();

  /// Applies device limits (threads, hash, battery saver) before the next
  /// search.
  void applyProfile(EngineProfile profile);

  EngineProfile get profile;

  /// Strength for subsequent searches.
  void setStrength(StrengthSetting strength);

  StrengthSetting get strength;

  /// Queues `ucinewgame` (clears the transposition table).
  void newGame();

  /// Appends a UCI option to be sent before the next search.
  void setOption(String name, Object value);

  /// Starts a search. Throws [InvalidFenException] synchronously if [request]
  /// carries an invalid FEN, and [EngineException] if the engine is disposed.
  SearchSession search(SearchRequest request);

  /// Stops the current search (it completes as cancelled).
  Future<void> stop();

  /// Stops low-priority analysis and holds new work (used when backgrounded).
  void pause();

  void resume();

  /// Tears the engine down and starts a fresh one.
  Future<void> restart();

  Future<void> dispose();
}

/// Thrown internally when a job is cancelled.
class SearchCancelled implements Exception {
  const SearchCancelled(this.reason);
  final String reason;
}
