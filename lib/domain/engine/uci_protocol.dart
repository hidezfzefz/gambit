import 'package:dartchess/dartchess.dart';

import '../../core/errors.dart';
import '../../core/utils/fen_validator.dart';
import 'evaluation.dart';

/// Parsed UCI `info` line.
class UciInfo {
  const UciInfo({
    this.depth,
    this.seldepth,
    this.multipv,
    this.nodes,
    this.nps,
    this.hashfull,
    this.timeMs,
    this.score,
    this.pv = const [],
    this.currmoveNumber,
    this.currmove,
    this.string,
    this.refutation = const [],
  });

  final int? depth;
  final int? seldepth;
  final int? multipv;
  final int? nodes;
  final int? nps;
  final int? hashfull;
  final int? timeMs;
  final UciScore? score;

  /// Principal variation in UCI notation (engine format, e.g. `e1g1`).
  final List<String> pv;
  final int? currmoveNumber;
  final String? currmove;
  final String? string;
  final List<String> refutation;

  bool get isPvLine => score != null && pv.isNotEmpty;
}

/// Parsed UCI `bestmove` line.
class UciBestMove {
  const UciBestMove({this.move, this.ponder});

  /// `null` when the engine reports `bestmove (none)` (no legal move).
  final String? move;
  final String? ponder;
}

/// A UCI option advertised by the engine (`option name ... type ...`).
class UciOption {
  const UciOption({
    required this.name,
    required this.type,
    this.defaultValue,
    this.min,
    this.max,
    this.vars = const [],
  });

  final String name;
  final String type;
  final String? defaultValue;
  final int? min;
  final int? max;
  final List<String> vars;
}

/// Pure functions that translate between Gambit and the UCI protocol.
abstract final class Uci {
  /// Parses a full `info ...` line. Returns `null` for other lines.
  static UciInfo? parseInfo(String line) {
    if (!line.startsWith('info ')) return null;
    final tokens = line.split(RegExp(r'\s+'));
    int? depth, seldepth, multipv, nodes, nps, hashfull, timeMs, currmoveNumber;
    UciScore? score;
    var pv = <String>[];
    var refutation = <String>[];
    String? currmove;
    String? string;

    var i = 1;
    while (i < tokens.length) {
      final token = tokens[i];
      switch (token) {
        case 'depth':
          depth = _intAt(tokens, i + 1);
          i += 2;
        case 'seldepth':
          seldepth = _intAt(tokens, i + 1);
          i += 2;
        case 'multipv':
          multipv = _intAt(tokens, i + 1);
          i += 2;
        case 'nodes':
          nodes = _intAt(tokens, i + 1);
          i += 2;
        case 'nps':
          nps = _intAt(tokens, i + 1);
          i += 2;
        case 'hashfull':
          hashfull = _intAt(tokens, i + 1);
          i += 2;
        case 'time':
          timeMs = _intAt(tokens, i + 1);
          i += 2;
        case 'tbhits':
        case 'cpuload':
          i += 2;
        case 'currmove':
          currmove = i + 1 < tokens.length ? tokens[i + 1] : null;
          i += 2;
        case 'currmovenumber':
          currmoveNumber = _intAt(tokens, i + 1);
          i += 2;
        case 'score':
          final parsed = _parseScore(tokens, i + 1);
          score = parsed.$1;
          i = parsed.$2;
        case 'pv':
          pv = tokens.sublist(i + 1).where((t) => t.isNotEmpty).toList();
          i = tokens.length;
        case 'refutation':
          // `refutation <move> <moves...>` runs until the next keyword; keep
          // it simple and consume the rest (Stockfish emits it last).
          refutation = tokens.sublist(i + 1).where((t) => t.isNotEmpty).toList();
          i = tokens.length;
        case 'string':
          string = tokens.sublist(i + 1).join(' ');
          i = tokens.length;
        default:
          // Unknown keyword: skip it so a newer engine cannot break parsing.
          i += 1;
      }
    }

    return UciInfo(
      depth: depth,
      seldepth: seldepth,
      multipv: multipv,
      nodes: nodes,
      nps: nps,
      hashfull: hashfull,
      timeMs: timeMs,
      score: score,
      pv: pv,
      currmoveNumber: currmoveNumber,
      currmove: currmove,
      string: string,
      refutation: refutation,
    );
  }

  static (UciScore, int) _parseScore(List<String> tokens, int start) {
    var i = start;
    int? cp;
    int? mate;
    if (i < tokens.length) {
      if (tokens[i] == 'cp' && i + 1 < tokens.length) {
        cp = int.tryParse(tokens[i + 1]);
        i += 2;
      } else if (tokens[i] == 'mate' && i + 1 < tokens.length) {
        mate = int.tryParse(tokens[i + 1]);
        i += 2;
      } else {
        i += 1;
      }
    }
    var lower = false;
    var upper = false;
    while (i < tokens.length && (tokens[i] == 'lowerbound' || tokens[i] == 'upperbound')) {
      if (tokens[i] == 'lowerbound') lower = true;
      if (tokens[i] == 'upperbound') upper = true;
      i += 1;
    }
    return (UciScore(cp: cp, mate: mate, lowerbound: lower, upperbound: upper), i);
  }

  static int? _intAt(List<String> tokens, int index) {
    if (index < 0 || index >= tokens.length) return null;
    return int.tryParse(tokens[index]);
  }

  /// Parses `bestmove e2e4 ponder e7e5`.
  static UciBestMove? parseBestMove(String line) {
    if (!line.startsWith('bestmove')) return null;
    final tokens = line.split(RegExp(r'\s+'));
    String? move;
    String? ponder;
    for (var i = 1; i < tokens.length; i++) {
      if (tokens[i] == 'ponder' && i + 1 < tokens.length) {
        ponder = tokens[i + 1];
        i += 1;
      } else if (i == 1) {
        move = tokens[i];
      }
    }
    if (move == 'none' || move == '(none)' || move == '0000') move = null;
    return UciBestMove(move: move, ponder: ponder);
  }

  /// Parses `option name Hash type spin default 16 min 1 max 33554432`.
  static UciOption? parseOption(String line) {
    if (!line.startsWith('option name ')) return null;
    final rest = line.substring('option name '.length);
    final typeIndex = rest.indexOf(' type ');
    if (typeIndex < 0) return null;
    final name = rest.substring(0, typeIndex).trim();
    final afterType = rest.substring(typeIndex + ' type '.length);
    final tokens = afterType.split(RegExp(r'\s+'));
    final type = tokens.isNotEmpty ? tokens.first : 'string';
    String? defaultValue;
    int? min;
    int? max;
    final vars = <String>[];
    var i = 1;
    while (i < tokens.length) {
      switch (tokens[i]) {
        case 'default':
          // `default` values may contain spaces; assume single token for
          // engine options we care about (spin/check) and join for strings.
          if (type == 'string' || type == 'action' || type == 'button') {
            defaultValue = tokens.sublist(i + 1).join(' ');
            i = tokens.length;
          } else {
            defaultValue = i + 1 < tokens.length ? tokens[i + 1] : null;
            i += 2;
          }
        case 'min':
          min = _intAt(tokens, i + 1);
          i += 2;
        case 'max':
          max = _intAt(tokens, i + 1);
          i += 2;
        case 'var':
          if (i + 1 < tokens.length) vars.add(tokens[i + 1]);
          i += 2;
        default:
          i += 1;
      }
    }
    return UciOption(
      name: name,
      type: type,
      defaultValue: defaultValue,
      min: min,
      max: max,
      vars: vars,
    );
  }
}

/// Builders for every command Gambit sends to Stockfish.
///
/// Every value that could contain user input is validated here, and every FEN
/// passes through [FenValidator] first. Stockfish 19 aborts on an invalid
/// position, so a builder that cannot produce a safe command throws instead.
abstract final class UciCommand {
  static final RegExp _uciMove = RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$');
  static final RegExp _uciDrop = RegExp(r'^[pnbrqPNBRQ]@[a-h][1-8]$');

  static String uci() => 'uci';
  static String isReady() => 'isready';
  static String uciNewGame() => 'ucinewgame';
  static String stop() => 'stop';
  static String ponderHit() => 'ponderhit';
  static String quit() => 'quit';

  /// `setoption name <name> value <value>`.
  ///
  /// Option names are restricted to printable ASCII without newlines. Values
  /// are likewise single-line.
  static String setOption(String name, Object value) {
    _ensureSingleLine(name, 'option name');
    final text = value is bool ? (value ? 'true' : 'false') : '$value';
    _ensureSingleLine(text, 'option value');
    if (name.isEmpty) throw const EngineException('Refusing to send an empty option name.');
    if (text.isEmpty) return 'setoption name $name';
    return 'setoption name $name value $text';
  }

  /// `position fen <validated fen> [moves ...]`.
  ///
  /// [fen] is validated with [FenValidator]. Moves are validated for syntax
  /// and legality by replaying them on the position. [moves] must be in
  /// engine UCI (castling as king destination, e.g. `e1g1`).
  static String position({required String fen, List<String> moves = const []}) {
    final check = FenValidator.check(fen);
    var board = check.requirePosition(fen);
    final buffer = StringBuffer('position fen ${board.fen}');
    if (moves.isNotEmpty) {
      buffer.write(' moves');
      for (final moveText in moves) {
        _ensureSingleLine(moveText, 'move');
        if (!_uciMove.hasMatch(moveText) && !_uciDrop.hasMatch(moveText)) {
          throw EngineException('Refusing to send malformed move "$moveText" to the engine.');
        }
        final move = Move.parse(moveText);
        if (move == null || board.rule != Rule.chess || !board.isLegal(move)) {
          throw EngineException('Refusing to send illegal move "$moveText" in position ${board.fen}.');
        }
        board = board.play(move);
        buffer.write(' $moveText');
      }
    }
    return buffer.toString();
  }

  /// `go` with a supported limit. At least one limit must be present.
  static String go({int? depth, int? movetimeMs, int? nodes, int? mate, bool infinite = false}) {
    if (infinite) {
      if (depth != null || movetimeMs != null || nodes != null || mate != null) {
        throw const EngineException('go infinite cannot be combined with other limits.');
      }
      return 'go infinite';
    }
    final parts = <String>['go'];
    if (depth != null) {
      if (depth < 1 || depth > 245) throw EngineException('Invalid search depth $depth.');
      parts.add('depth $depth');
    }
    if (movetimeMs != null) {
      if (movetimeMs < 10 || movetimeMs > 600000) {
        throw EngineException('Invalid movetime ${movetimeMs}ms.');
      }
      parts.add('movetime $movetimeMs');
    }
    if (nodes != null) {
      if (nodes < 1) throw EngineException('Invalid node limit $nodes.');
      parts.add('nodes $nodes');
    }
    if (mate != null) {
      if (mate < 1) throw EngineException('Invalid mate limit $mate.');
      parts.add('mate $mate');
    }
    if (parts.length == 1) throw const EngineException('A search needs a limit.');
    return parts.join(' ');
  }

  /// `go movetime` etc. built from optional parameters without extra checks.
  static String goWithTime(int movetimeMs) => go(movetimeMs: movetimeMs);

  static void _ensureSingleLine(String value, String what) {
    if (value.contains('\n') || value.contains('\r') || value.contains('\u0000')) {
      throw EngineException('Refusing to inject a newline into the engine $what.');
    }
  }
}

/// Conversion between `dartchess` moves and Stockfish's UCI castling format.
///
/// Internally `dartchess` represents castling as the king moving onto its own
/// rook (`e1h1`). Stockfish in standard chess expects and emits the king's
/// destination (`e1g1`). These helpers translate at the engine boundary.
abstract final class EngineMoves {
  /// Converts a legal `dartchess` move to the string Stockfish expects.
  static String toEngine(Position position, Move move) {
    if (move is! NormalMove) return move.uci;
    final piece = position.board.pieceAt(move.from);
    if (piece != null && piece.role == Role.king) {
      final delta = move.to - move.from;
      if (delta.abs() == 2) {
        return NormalMove(from: move.from, to: move.to, promotion: move.promotion).uci;
      }
      // King move onto own rook on the back rank = castling.
      final ownRook = position.board.pieceAt(move.to)?.role == Role.rook &&
          position.board.pieceAt(move.to)?.color == position.turn;
      if (ownRook && (move.from >> 3) == (move.to >> 3)) {
        final kingTo = delta > 0 ? Square(move.from + 2) : Square(move.from - 2);
        return NormalMove(from: move.from, to: kingTo).uci;
      }
    }
    return move.uci;
  }

  static List<String> lineToEngine(Position start, List<String> dartUciMoves) {
    final out = <String>[];
    var pos = start;
    for (final text in dartUciMoves) {
      final move = Move.parse(text);
      if (move == null || !pos.isLegal(move)) {
        // Already-normalized engine moves (king to g1/c1) are passed through.
        out.add(text);
        final parsed = Move.parse(text);
        if (parsed != null && pos.isLegal(parsed)) pos = pos.play(parsed);
        continue;
      }
      out.add(toEngine(pos, move));
      pos = pos.play(move);
    }
    return out;
  }

  /// Parses a Stockfish `bestmove`/PV move into a legal, `dartchess`-normalized
  /// [Move] for [position]. Returns `null` if it is not legal.
  static Move? fromEngine(Position position, String uci) {
    if (!_validShape.hasMatch(uci)) return null;
    final parsed = Move.parse(uci);
    if (parsed is! NormalMove) return parsed != null && position.isLegal(parsed) ? parsed : null;
    var move = parsed;
    final piece = position.board.pieceAt(move.from);
    if (piece != null && piece.role == Role.king && (move.to - move.from).abs() == 2) {
      final side = (move.to > move.from) ? CastlingSide.king : CastlingSide.queen;
      final rookSquare = position.castles.rookOf(position.turn, side);
      if (rookSquare != null) {
        move = NormalMove(from: move.from, to: rookSquare);
      }
    }
    return position.isLegal(move) ? move : null;
  }

  /// Replays a PV line from [start], returning legal normalized moves.
  static List<Move> pvMoves(Position start, List<String> engineUciLine, {int max = 12}) {
    final result = <Move>[];
    var pos = start;
    for (final text in engineUciLine) {
      if (result.length >= max) break;
      final move = fromEngine(pos, text);
      if (move == null) break;
      result.add(move);
      pos = pos.play(move);
    }
    return result;
  }

  static final RegExp _validShape = RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$');
}
