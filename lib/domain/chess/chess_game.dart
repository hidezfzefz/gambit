import 'package:dartchess/dartchess.dart';

import '../../core/errors.dart';
import '../../core/utils/fen_validator.dart';
import '../engine/uci_protocol.dart';

/// Result of a game.
enum GameResult {
  whiteWins,
  blackWins,
  draw,
  ongoing;

  bool get isOver => this != GameResult.ongoing;

  Side? get winner => switch (this) {
        GameResult.whiteWins => Side.white,
        GameResult.blackWins => Side.black,
        _ => null,
      };

  String get pgn => switch (this) {
        GameResult.whiteWins => '1-0',
        GameResult.blackWins => '0-1',
        GameResult.draw => '1/2-1/2',
        GameResult.ongoing => '*',
      };

  String get label => switch (this) {
        GameResult.whiteWins => 'White wins',
        GameResult.blackWins => 'Black wins',
        GameResult.draw => 'Draw',
        GameResult.ongoing => 'In progress',
      };

  static GameResult fromPgn(String? value) => switch (value) {
        '1-0' => GameResult.whiteWins,
        '0-1' => GameResult.blackWins,
        '1/2-1/2' || '½-½' => GameResult.draw,
        _ => GameResult.ongoing,
      };

  /// Result from the perspective of [side].
  GameResult forSide(Side side) {
    if (this == GameResult.ongoing || this == GameResult.draw) return this;
    return winner == side ? GameResult.whiteWins : GameResult.blackWins;
  }
}

/// Standard chess time controls. `initialSeconds == 0` means no clock.
class TimeControl {
  const TimeControl({required this.initialSeconds, this.incrementSeconds = 0});

  static const TimeControl unlimited = TimeControl(initialSeconds: 0);
  static const TimeControl blitz3_2 = TimeControl(initialSeconds: 180, incrementSeconds: 2);
  static const TimeControl blitz5 = TimeControl(initialSeconds: 300);
  static const TimeControl rapid10 = TimeControl(initialSeconds: 600);
  static const TimeControl rapid15_10 = TimeControl(initialSeconds: 900, incrementSeconds: 10);

  final int initialSeconds;
  final int incrementSeconds;

  bool get isUnlimited => initialSeconds <= 0;

  String get pgn => isUnlimited ? '-' : '$initialSeconds+$incrementSeconds';

  String get label {
    if (isUnlimited) return 'Casual · no clock';
    String fmt(int s) => s % 60 == 0 ? '${s ~/ 60} min' : '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    return incrementSeconds > 0 ? '${fmt(initialSeconds)} + ${incrementSeconds}s' : fmt(initialSeconds);
  }

  static TimeControl? parsePgn(String? value) {
    if (value == null || value == '-' || value.isEmpty) return null;
    final parts = value.split('+');
    final base = int.tryParse(parts.first);
    if (base == null) return null;
    final inc = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    return TimeControl(initialSeconds: base, incrementSeconds: inc);
  }

  @override
  bool operator ==(Object other) =>
      other is TimeControl && other.initialSeconds == initialSeconds && other.incrementSeconds == incrementSeconds;

  @override
  int get hashCode => Object.hash(initialSeconds, incrementSeconds);
}

/// A single move of a recorded game, with everything needed to replay or
/// review it without re-parsing SAN.
class PlayedMove {
  const PlayedMove({
    required this.san,
    required this.uci,
    required this.fenBefore,
    required this.fenAfter,
    this.spent,
    this.clockAfter,
  });

  final String san;

  /// `dartchess` UCI (castling is encoded as king-onto-rook, e.g. `e1h1`).
  final String uci;
  final String fenBefore;
  final String fenAfter;

  /// Time the mover spent on this move, when a clock was running.
  final Duration? spent;

  /// The mover's remaining clock after this move (before increment display
  /// conventions are applied), when a clock was running.
  final Duration? clockAfter;

  /// The side that made this move.
  Side get side => fenBefore.split(' ')[1] == 'b' ? Side.black : Side.white;

  int get plyNumber => int.parse(fenBefore.split(' ')[5]) * 2 - (side == Side.white ? 1 : 0);

  String get moveNumberLabel {
    final n = (plyNumber + 1) ~/ 2;
    return side == Side.white ? '$n.' : '$n...';
  }

  PlayedMove copyWith({Duration? spent, Duration? clockAfter}) => PlayedMove(
        san: san,
        uci: uci,
        fenBefore: fenBefore,
        fenAfter: fenAfter,
        spent: spent ?? this.spent,
        clockAfter: clockAfter ?? this.clockAfter,
      );

  Map<String, dynamic> toJson() => {
        'san': san,
        'uci': uci,
        'fenBefore': fenBefore,
        'fenAfter': fenAfter,
        if (spent != null) 'spentMs': spent!.inMilliseconds,
        if (clockAfter != null) 'clockAfterMs': clockAfter!.inMilliseconds,
      };

  factory PlayedMove.fromJson(Map<String, dynamic> json) => PlayedMove(
        san: json['san'] as String,
        uci: json['uci'] as String,
        fenBefore: json['fenBefore'] as String,
        fenAfter: json['fenAfter'] as String,
        spent: (json['spentMs'] as num?) == null ? null : Duration(milliseconds: (json['spentMs'] as num).toInt()),
        clockAfter:
            (json['clockAfterMs'] as num?) == null ? null : Duration(milliseconds: (json['clockAfterMs'] as num).toInt()),
      );
}

/// Builds a legal move list one move at a time.
///
/// Every move is applied through `dartchess`; SAN, UCI and the resulting FEN
/// are recorded together. Importers, the play controller and tests all use
/// this so there is exactly one path that creates a game record.
class GameBuilder {
  GameBuilder({String? startFen}) : startFen = _resolveStart(startFen) {
    _position = FenValidator.check(this.startFen).requirePosition(this.startFen);
    _positions.add(_position);
  }

  final String startFen;
  late Position _position;
  final List<PlayedMove> moves = [];
  final List<Position> _positions = [];
  final List<PlayedMove> _history = [];

  static String _resolveStart(String? fen) {
    if (fen == null || fen.trim().isEmpty) return Chess.initial.fen;
    final check = FenValidator.check(fen);
    if (!check.isValid) {
      throw InvalidFenException(fen, check.errorCode ?? 'invalid', check.errorMessage ?? 'Invalid starting FEN');
    }
    return check.position!.fen;
  }

  Position get position => _position;

  /// Position after every ply, starting with the initial position.
  List<Position> get positions => List.unmodifiable(_positions);

  /// Plays a legal SAN move. Returns the applied [Move], or `null` if the SAN is
  /// illegal in the current position.
  Move? playSan(String san, {Duration? spent, Duration? clockAfter}) {
    final cleaned = sanitizeSan(san);
    final move = _position.parseSan(cleaned);
    if (move == null) return null;
    playMove(move, spent: spent, clockAfter: clockAfter);
    return move;
  }

  /// Plays an engine-format UCI move (castling as `e1g1`), normalised to a
  /// `dartchess` move. Returns `null` when illegal or malformed.
  Move? playUci(String uci, {Duration? spent, Duration? clockAfter}) {
    final move = EngineMoves.fromEngine(_position, uci.trim());
    if (move == null) return null;
    playMove(move, spent: spent, clockAfter: clockAfter);
    return move;
  }

  /// Applies a legal [Move]. Throws [PlayException] if it is not legal.
  PlayedMove playMove(Move move, {Duration? spent, Duration? clockAfter}) {
    final before = _position;
    if (!before.isLegal(move)) {
      throw PlayException('Illegal move ${move.uci} in ${before.fen}');
    }
    final after = before.play(move);
    final (_, san) = before.makeSan(move);
    final record = PlayedMove(
      san: san,
      uci: move.uci,
      fenBefore: before.fen,
      fenAfter: after.fen,
      spent: spent,
      clockAfter: clockAfter,
    );
    moves.add(record);
    _history.add(record);
    _positions.add(after);
    _position = after;
    return record;
  }

  /// Undoes the last [count] plies (used by takebacks when restoring a game).
  bool undo([int count = 1]) {
    var done = 0;
    while (done < count && moves.isNotEmpty) {
      moves.removeLast();
      _positions.removeLast();
      done++;
    }
    if (done == 0) return false;
    _position = _positions.last;
    return true;
  }

  /// Standard SAN cleanup: strips check/mate/annotation suffixes that some PGN
  /// writers append in ways `parseSan` already tolerates, and normalises
  /// castles and promotion notation.
  static String sanitizeSan(String raw) {
    var san = raw.trim();
    san = san.replaceAll('0-0-0', 'O-O-O').replaceAll('0-0', 'O-O');
    san = san.replaceAll(RegExp(r'[!?]+$'), '');
    // Strip common annotation glyphs glued to the end.
    san = san.replaceAll(RegExp(r'[\u2605\u2606]+$'), '');
    return san;
  }
}

/// Full record of a finished or in-progress game. Immutable.
class ChessGame {
  const ChessGame({
    required this.id,
    required this.headers,
    required this.startFen,
    required this.moves,
    required this.result,
    required this.createdAt,
    this.termination,
    this.playerColor,
    this.opponentName,
    this.opponentBotId,
    this.timeControl,
    this.whiteAccuracy,
    this.blackAccuracy,
    this.openingCode,
    this.openingName,
    this.source = 'local',
    this.pgnSource,
    this.url,
  });

  final String id;
  final Map<String, String> headers;
  final String startFen;
  final List<PlayedMove> moves;
  final GameResult result;
  final DateTime createdAt;

  /// PGN Termination value: `normal`, `time forfeit`, `abandoned`, ...
  final String? termination;

  /// Side the human played in a vs-bot game, if applicable.
  final Side? playerColor;
  final String? opponentName;
  final String? opponentBotId;
  final TimeControl? timeControl;
  final double? whiteAccuracy;
  final double? blackAccuracy;
  final String? openingCode;
  final String? openingName;
  final String source;
  final String? pgnSource;
  final String? url;

  String get white => headers['White'] ?? 'White';
  String get black => headers['Black'] ?? 'Black';
  String get event => headers['Event'] ?? 'Gambit';
  String get dateLabel => headers['Date'] ?? '';
  String get resultPgn => result.pgn;

  bool get reviewed => whiteAccuracy != null && blackAccuracy != null;

  /// Replays all moves to get every position. Throws [InvalidFenException] /
  /// [PlayException] if the stored record is corrupt.
  List<Position> positions() {
    final start = FenValidator.check(startFen);
    var pos = start.requirePosition(startFen);
    final out = <Position>[pos];
    for (final m in moves) {
      final move = Move.parse(m.uci);
      if (move == null || !pos.isLegal(move)) {
        throw PlayException('Corrupt game record: illegal stored move ${m.uci}');
      }
      pos = pos.play(move);
      out.add(pos);
    }
    return out;
  }

  Position positionAtPly(int ply) {
    final start = FenValidator.check(startFen).requirePosition(startFen);
    if (ply <= 0) return start;
    var pos = start;
    final limit = ply.clamp(0, moves.length);
    for (var i = 0; i < limit; i++) {
      final move = Move.parse(moves[i].uci);
      if (move == null || !pos.isLegal(move)) {
        throw PlayException('Corrupt game record at ply $i');
      }
      pos = pos.play(move);
    }
    return pos;
  }

  ChessGame copyWith({
    Map<String, String>? headers,
    List<PlayedMove>? moves,
    GameResult? result,
    String? termination,
    double? whiteAccuracy,
    double? blackAccuracy,
    String? openingCode,
    String? openingName,
  }) =>
      ChessGame(
        id: id,
        headers: headers ?? this.headers,
        startFen: startFen,
        moves: moves ?? this.moves,
        result: result ?? this.result,
        createdAt: createdAt,
        termination: termination ?? this.termination,
        playerColor: playerColor,
        opponentName: opponentName,
        opponentBotId: opponentBotId,
        timeControl: timeControl,
        whiteAccuracy: whiteAccuracy ?? this.whiteAccuracy,
        blackAccuracy: blackAccuracy ?? this.blackAccuracy,
        openingCode: openingCode ?? this.openingCode,
        openingName: openingName ?? this.openingName,
        source: source,
        pgnSource: pgnSource,
        url: url,
      );

  Map<String, dynamic> toJson() => {
        'v': 1,
        'id': id,
        'headers': headers,
        'startFen': startFen,
        'moves': moves.map((m) => m.toJson()).toList(),
        'result': result.name,
        'createdAt': createdAt.toUtc().toIso8601String(),
        if (termination != null) 'termination': termination,
        if (playerColor != null) 'playerColor': playerColor!.name,
        if (opponentName != null) 'opponentName': opponentName,
        if (opponentBotId != null) 'opponentBotId': opponentBotId,
        if (timeControl != null) 'timeControl': timeControl!.pgn,
        if (whiteAccuracy != null) 'whiteAccuracy': whiteAccuracy,
        if (blackAccuracy != null) 'blackAccuracy': blackAccuracy,
        if (openingCode != null) 'openingCode': openingCode,
        if (openingName != null) 'openingName': openingName,
        'source': source,
        if (pgnSource != null) 'pgnSource': pgnSource,
        if (url != null) 'url': url,
      };

  factory ChessGame.fromJson(Map<String, dynamic> json) {
    final headers = <String, String>{};
    (json['headers'] as Map?)?.forEach((k, v) => headers['$k'] = '$v');
    final moves = (json['moves'] as List? ?? const [])
        .map((m) => PlayedMove.fromJson(Map<String, dynamic>.from(m as Map)))
        .toList();
    return ChessGame(
      id: json['id'] as String,
      headers: headers,
      startFen: json['startFen'] as String? ?? Chess.initial.fen,
      moves: List.unmodifiable(moves),
      result: GameResult.values.firstWhere(
        (r) => r.name == json['result'],
        orElse: () => GameResult.ongoing,
      ),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '')?.toLocal() ?? DateTime.now(),
      termination: json['termination'] as String?,
      playerColor: json['playerColor'] == null
          ? null
          : (json['playerColor'] == 'black' ? Side.black : Side.white),
      opponentName: json['opponentName'] as String?,
      opponentBotId: json['opponentBotId'] as String?,
      timeControl: TimeControl.parsePgn(json['timeControl'] as String?),
      whiteAccuracy: (json['whiteAccuracy'] as num?)?.toDouble(),
      blackAccuracy: (json['blackAccuracy'] as num?)?.toDouble(),
      openingCode: json['openingCode'] as String?,
      openingName: json['openingName'] as String?,
      source: json['source'] as String? ?? 'local',
      pgnSource: json['pgnSource'] as String?,
      url: json['url'] as String?,
    );
  }

  /// Builds a game from a [GameBuilder] and metadata.
  factory ChessGame.fromBuilder({
    required String id,
    required GameBuilder builder,
    required Map<String, String> headers,
    required GameResult result,
    required DateTime createdAt,
    String? termination,
    Side? playerColor,
    String? opponentName,
    String? opponentBotId,
    TimeControl? timeControl,
    String source = 'local',
    String? pgnSource,
    String? url,
  }) {
    final allHeaders = <String, String>{
      'Event': 'Gambit',
      'Site': 'Gambit (offline)',
      'Date': _pgnDate(createdAt),
      'Round': '-',
      'White': 'White',
      'Black': 'Black',
      ...headers,
      'Result': result.pgn,
    };
    if (builder.startFen != Chess.initial.fen) {
      allHeaders['SetUp'] = '1';
      allHeaders['FEN'] = builder.startFen;
    } else {
      allHeaders.remove('SetUp');
      allHeaders.remove('FEN');
    }
    if (termination != null) allHeaders['Termination'] = termination;
    if (timeControl != null && !timeControl.isUnlimited) {
      allHeaders['TimeControl'] = timeControl.pgn;
    }
    return ChessGame(
      id: id,
      headers: allHeaders,
      startFen: builder.startFen,
      moves: List.unmodifiable(builder.moves),
      result: result,
      createdAt: createdAt,
      termination: termination,
      playerColor: playerColor,
      opponentName: opponentName,
      opponentBotId: opponentBotId,
      timeControl: timeControl,
      source: source,
      pgnSource: pgnSource,
      url: url,
    );
  }

  static String _pgnDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';
}
