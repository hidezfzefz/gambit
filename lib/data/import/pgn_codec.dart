import 'package:dartchess/dartchess.dart';

import '../../core/utils/fen_validator.dart';
import '../../domain/chess/chess_game.dart';

/// Outcome of importing a PGN document.
class PgnImportResult {
  const PgnImportResult({required this.games, required this.errors});

  final List<ChessGame> games;

  /// One human-readable line per game that could not be imported.
  final List<String> errors;

  bool get hasGames => games.isNotEmpty;
}

/// Reads and writes PGN using `dartchess`'s parser for reading and a strict,
/// deterministic writer for export.
abstract final class PgnCodec {
  static final RegExp _clockPattern = RegExp(r'\[%clk\s+(\d+):(\d{1,2}):(\d{1,2}(?:\.\d+)?)\]');

  /// Parses every game in [pgn]. Invalid or illegal games are skipped and
  /// reported in [PgnImportResult.errors]; they never abort the whole import.
  static PgnImportResult parseMany(String pgn, {String source = 'pgn', String? pgnSource}) {
    final text = pgn.trim();
    if (text.isEmpty) {
      return const PgnImportResult(games: [], errors: ['The PGN is empty.']);
    }
    final List<PgnGame<PgnNodeData>> parsed;
    try {
      parsed = PgnGame.parseMultiGamePgn(
        text,
        initHeaders: PgnGame.emptyHeaders,
      );
    } catch (e) {
      return PgnImportResult(games: const [], errors: ['Could not parse PGN: $e']);
    }
    if (parsed.isEmpty) {
      return const PgnImportResult(games: [], errors: ['No games were found in that PGN.']);
    }

    final games = <ChessGame>[];
    final errors = <String>[];
    for (var i = 0; i < parsed.length; i++) {
      try {
        final game = _fromParsed(parsed[i], source: source, pgnSource: pgnSource);
        games.add(game);
      } catch (e) {
        errors.add('Game ${i + 1}: ${_cleanError(e)}');
      }
    }
    return PgnImportResult(games: games, errors: errors);
  }

  /// Parses a single PGN, returning its first game or throwing.
  static ChessGame parseOne(String pgn, {String source = 'pgn', String? pgnSource}) {
    final result = parseMany(pgn, source: source, pgnSource: pgnSource);
    if (result.games.isEmpty) {
      throw FormatException(result.errors.isEmpty ? 'No games found.' : result.errors.first);
    }
    return result.games.first;
  }

  static ChessGame _fromParsed(PgnGame<PgnNodeData> game, {required String source, String? pgnSource}) {
    final rawHeaders = <String, String>{};
    game.headers.forEach((key, value) {
      if (key.trim().isEmpty) return;
      rawHeaders[key.trim()] = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    });

    // Validates the FEN header (if any) before dartchess touches it.
    final fenHeader = rawHeaders['FEN'];
    Position start;
    if (fenHeader != null && fenHeader.trim().isNotEmpty) {
      final check = FenValidator.check(fenHeader);
      if (!check.isValid) {
        throw FormatException('Invalid FEN header: ${check.errorMessage}');
      }
      start = check.position!;
    } else {
      start = Chess.initial;
    }

    final builder = GameBuilder(startFen: start.fen);
    final timeControl = TimeControl.parsePgn(rawHeaders['TimeControl']);
    final initialSeconds = timeControl?.initialSeconds ?? 0;
    final increment = timeControl?.incrementSeconds ?? 0;

    // Remaining clock per side, used to derive time spent per move.
    var whiteClock = initialSeconds > 0 ? Duration(seconds: initialSeconds) : null;
    var blackClock = initialSeconds > 0 ? Duration(seconds: initialSeconds) : null;

    var ply = 0;
    for (final node in game.moves.mainline()) {
      final comments = <String>[...?node.startingComments, ...?node.comments];
      Duration? clockAfter;
      for (final comment in comments) {
        final match = _clockPattern.firstMatch(comment);
        if (match != null) {
          final h = int.parse(match.group(1)!);
          final m = int.parse(match.group(2)!);
          final s = double.parse(match.group(3)!);
          clockAfter = Duration(milliseconds: (h * 3600000 + m * 60000 + (s * 1000).round()));
        }
      }

      final moverIsWhite = builder.position.turn == Side.white;
      final previousClock = moverIsWhite ? whiteClock : blackClock;
      Duration? spent;
      if (clockAfter != null && previousClock != null && timeControl != null) {
        final elapsed = previousClock + Duration(seconds: increment) - clockAfter;
        // Clamp nonsense (corrupt comments) to a sane range.
        if (elapsed >= Duration.zero && elapsed < const Duration(hours: 6)) {
          spent = elapsed;
        }
      }

      final move = builder.playSan(node.san, spent: spent, clockAfter: clockAfter);
      if (move == null) {
        throw FormatException('Illegal move "${node.san}" at ply ${ply + 1} in ${builder.position.fen}');
      }
      if (clockAfter != null) {
        // The `[%clk]` annotation is the clock shown after the move, i.e. it
        // already includes the mover's increment. That is also the clock the
        // player starts their next move with.
        if (moverIsWhite) {
          whiteClock = clockAfter;
        } else {
          blackClock = clockAfter;
        }
      } else if (previousClock != null) {
        // No clock comment for this move: the clock still runs down for the
        // purpose of computing the next move's spent time.
        final fallback = previousClock + Duration(seconds: increment);
        if (moverIsWhite) {
          whiteClock = fallback;
        } else {
          blackClock = fallback;
        }
      }
      ply++;
    }

    // Result: prefer the header, but fall back to the final position when the
    // PGN leaves it as '*'.
    var result = GameResult.fromPgn(rawHeaders['Result']);
    final finalPos = builder.position;
    if (result == GameResult.ongoing) {
      if (finalPos.isCheckmate) {
        result = finalPos.turn == Side.white ? GameResult.blackWins : GameResult.whiteWins;
      } else if (finalPos.isStalemate || finalPos.isInsufficientMaterial) {
        result = GameResult.draw;
      }
    }
    rawHeaders['Result'] = result.pgn;

    final createdAt = _parseDate(rawHeaders['Date'], rawHeaders['UTCDate'], rawHeaders['UTCTime']);
    final headers = Map<String, String>.from(rawHeaders);
    // Keep the standard headers tidy. PGN importers often omit placeholders.
    headers.putIfAbsent('Event', () => 'Imported game');
    headers.putIfAbsent('Site', () => source == 'pgn' ? 'PGN import' : source);
    headers.putIfAbsent('Round', () => '-');
    headers.putIfAbsent('White', () => 'White');
    headers.putIfAbsent('Black', () => 'Black');

    final key = _dedupeKey(headers, builder.moves);
    final id = 'imp_${_fnv1a(key).toRadixString(16)}_${builder.moves.length}';

    final link = rawHeaders['Link'] ?? rawHeaders['GameURL'];
    final site = rawHeaders['Site'];
    final url = link ?? ((site != null && site.startsWith('http')) ? site : null);

    return ChessGame(
      id: id,
      headers: headers,
      startFen: builder.startFen,
      moves: List.unmodifiable(builder.moves),
      result: result,
      createdAt: createdAt,
      termination: rawHeaders['Termination'],
      timeControl: timeControl,
      openingCode: rawHeaders['ECO'],
      openingName: rawHeaders['Opening'],
      source: source,
      pgnSource: pgnSource,
      url: url,
    );
  }

  /// Serialises [game] to a complete, standards-compliant PGN.
  static String write(ChessGame game, {bool includeClocks = true}) {
    final buffer = StringBuffer();
    final headers = _orderedHeaders(game);
    for (final entry in headers) {
      buffer.writeln('[${entry.key} "${_escapeHeader(entry.value)}"]');
    }
    buffer.writeln();

    final tokens = <String>[];
    var moveNumber = int.parse(game.startFen.split(' ')[5]);
    var whiteToMove = game.startFen.split(' ')[1] == 'w';

    for (final move in game.moves) {
      if (whiteToMove) {
        tokens.add('$moveNumber.');
      } else if (tokens.isEmpty) {
        // Game starts with Black to move (custom FEN).
        tokens.add('$moveNumber...');
      }
      tokens.add(move.san);
      if (includeClocks && move.clockAfter != null) {
        tokens.add('{[%clk ${_formatClock(move.clockAfter!)}]}');
      }
      if (!whiteToMove) moveNumber++;
      whiteToMove = !whiteToMove;
    }
    tokens.add(game.result.pgn);

    // Wrap at 80 columns, keeping comments attached to their move.
    final line = StringBuffer();
    for (final token in tokens) {
      if (line.isEmpty) {
        line.write(token);
      } else if (line.length + 1 + token.length > 80) {
        buffer.writeln(line);
        line
          ..clear()
          ..write(token);
      } else {
        line.write(' $token');
      }
    }
    if (line.isNotEmpty) buffer.writeln(line);
    return '${buffer.toString().trimRight()}\n';
  }

  static List<MapEntry<String, String>> _orderedHeaders(ChessGame game) {
    const order = [
      'Event', 'Site', 'Date', 'Round', 'White', 'Black', 'Result',
      'WhiteElo', 'BlackElo', 'TimeControl', 'Termination', 'ECO', 'Opening',
      'Variant', 'SetUp', 'FEN',
    ];
    final merged = <String, String>{
      'Event': 'Gambit',
      'Site': 'Gambit (offline)',
      'Date': '????.??.??',
      'Round': '-',
      'White': 'White',
      'Black': 'Black',
      'Result': game.result.pgn,
      ...game.headers,
    };
    if (game.startFen != Chess.initial.fen) {
      merged['SetUp'] = '1';
      merged['FEN'] = game.startFen;
    } else {
      merged.remove('SetUp');
      merged.remove('FEN');
    }
    merged['Result'] = game.result.pgn;
    final out = <MapEntry<String, String>>[];
    for (final key in order) {
      final value = merged.remove(key);
      if (value != null) out.add(MapEntry(key, value));
    }
    merged.forEach((key, value) => out.add(MapEntry(key, value)));
    return out;
  }

  static String _escapeHeader(String value) =>
      value.replaceAll('\\', '\\\\').replaceAll('"', '\\"').replaceAll(RegExp(r'[\r\n]+'), ' ').trim();

  static String _formatClock(Duration d) {
    final totalSeconds = d.inMilliseconds / 1000;
    final h = totalSeconds ~/ 3600;
    final m = (totalSeconds % 3600) ~/ 60;
    final s = totalSeconds % 60;
    final sText = s == s.roundToDouble() ? s.round().toString().padLeft(2, '0') : s.toStringAsFixed(1).padLeft(4, '0');
    return '$h:${m.toString().padLeft(2, '0')}:$sText';
  }

  static DateTime _parseDate(String? date, String? utcDate, String? utcTime) {
    final d = (utcDate != null && utcDate != '????.??.??') ? utcDate : date;
    if (d == null || !RegExp(r'^\d{4}\.\d{2}\.\d{2}$').hasMatch(d)) return DateTime.now();
    final parts = d.split('.').map(int.parse).toList();
    var dateTime = DateTime.utc(parts[0], parts[1], parts[2]);
    if (utcTime != null && RegExp(r'^\d{2}:\d{2}:\d{2}$').hasMatch(utcTime)) {
      final t = utcTime.split(':').map(int.parse).toList();
      dateTime = DateTime.utc(parts[0], parts[1], parts[2], t[0], t[1], t[2]);
    }
    return dateTime.toLocal();
  }

  static String _dedupeKey(Map<String, String> headers, List<PlayedMove> moves) {
    final stable = [
      headers['White'], headers['Black'], headers['Date'], headers['TimeControl'],
      headers['WhiteElo'], headers['BlackElo'], headers['Site'], headers['Round'],
      ...moves.map((m) => m.san),
    ].join('|');
    return stable;
  }

  static int _fnv1a(String input) {
    var hash = 0x811c9dc5;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash;
  }

  static String _cleanError(Object e) {
    final text = e.toString().replaceFirst(RegExp(r'^FormatException:\s*'), '');
    return text.length > 160 ? '${text.substring(0, 157)}...' : text;
  }
}
