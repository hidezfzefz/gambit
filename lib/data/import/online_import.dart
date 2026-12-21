import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../core/errors.dart';
import '../../domain/chess/chess_game.dart';
import 'pgn_codec.dart';

/// Imports public games from Lichess or Chess.com by username.
///
/// Everything else in Gambit is offline; this is an explicit, opt-in network
/// action triggered by the user pressing "Import". No credentials or tokens are
/// needed and nothing is uploaded.
class OnlineImportService {
  OnlineImportService({http.Client? client, this.timeout = const Duration(seconds: 25)})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;
  final Duration timeout;

  static const String _userAgent = 'GambitChess/1.0 (offline Flutter chess app)';

  static final RegExp lichessUsernamePattern = RegExp(r'^[A-Za-z0-9_-]{2,30}$');
  static final RegExp chesscomUsernamePattern = RegExp(r'^[A-Za-z0-9_-]{2,50}$');

  static bool isValidLichessUsername(String value) => lichessUsernamePattern.hasMatch(value.trim());

  static bool isValidChesscomUsername(String value) => chesscomUsernamePattern.hasMatch(value.trim());

  static String? validateUsername(String value) {
    final name = value.trim();
    if (name.isEmpty) return 'Enter a username.';
    if (!RegExp(r'^[A-Za-z0-9_-]{2,50}$').hasMatch(name)) {
      return 'Usernames use 2–50 letters, digits, underscores or hyphens.';
    }
    return null;
  }

  /// Lichess user URL for opening in a browser (optional convenience).
  static Uri lichessProfileUri(String username) => Uri.https('lichess.org', '@/$username');

  static Uri chesscomProfileUri(String username) => Uri.https('chess.com', 'member/$username');

  /// Fetches up to [maxGames] recent public games from Lichess.
  ///
  /// Uses the public PGN export endpoint; Lichess sends NDJSON only when asked
  /// for JSON, so `application/x-chess-pgn` gives a clean multi-game PGN. Clock
  /// annotations (`[%clk]`) are included so imported games keep time usage.
  Future<List<ChessGame>> importLichess(String username, {int maxGames = 15}) async {
    final name = username.trim();
    final error = validateUsername(name);
    if (error != null) throw ImportException(error);
    final uri = Uri.https('lichess.org', '/api/games/user/$name', {
      'max': '${maxGames.clamp(1, 50)}',
      'clocks': 'true',
      'evals': 'false',
      'opening': 'true',
      'moves': 'true',
      'tags': 'true',
      'pgnInJson': 'false',
    });
    final body = await _getText(
      uri,
      headers: const {'Accept': 'application/x-chess-pgn'},
      notFound: 'No Lichess account named "$name" was found.',
    );
    final result = PgnCodec.parseMany(body, source: 'lichess', pgnSource: 'lichess');
    if (result.games.isEmpty) {
      throw ImportException(
        result.errors.isNotEmpty ? 'Lichess returned no importable games: ${result.errors.first}' : 'No public games found for "$name".',
      );
    }
    return _annotate(result.games, opponentFallback: 'Lichess');
  }

  /// Fetches up to [maxGames] recent public games from Chess.com's public
  /// archives API. Archives are monthly, so newer months are read first until
  /// enough games are collected.
  Future<List<ChessGame>> importChesscom(String username, {int maxGames = 15}) async {
    final name = username.trim();
    final error = validateUsername(name);
    if (error != null) throw ImportException(error);
    final archivesUri = Uri.https('api.chess.com', '/pub/player/${name.toLowerCase()}/games/archives');
    final archivesBody = await _getText(
      archivesUri,
      headers: const {'Accept': 'application/json'},
      notFound: 'No Chess.com account named "$name" was found.',
    );
    final List<String> archives;
    try {
      final decoded = jsonDecode(archivesBody);
      archives = ((decoded as Map)['archives'] as List? ?? const []).map((e) => '$e').toList();
    } catch (_) {
      throw const ImportException('Chess.com returned an unexpected response while listing game archives.');
    }
    if (archives.isEmpty) {
      throw ImportException('"$name" has no public games on Chess.com.');
    }

    final collected = <ChessGame>[];
    final failures = <String>[];
    // Archives are chronological; walk backwards from the most recent month.
    for (final archive in archives.reversed) {
      if (collected.length >= maxGames) break;
      final uri = Uri.tryParse(archive);
      if (uri == null || uri.scheme != 'https' || !uri.host.endsWith('chess.com')) {
        continue;
      }
      try {
        final body = await _getText(uri, headers: const {'Accept': 'application/json'}, notFound: 'Archive unavailable.');
        final decoded = jsonDecode(body);
        final games = (decoded as Map)['games'] as List? ?? const [];
        // Newest games are last in a monthly archive.
        for (final raw in games.reversed) {
          if (collected.length >= maxGames) break;
          if (raw is! Map) continue;
          final pgn = raw['pgn'];
          if (pgn is! String || pgn.trim().isEmpty) continue;
          final parsed = PgnCodec.parseMany(pgn, source: 'chesscom', pgnSource: 'chesscom');
          if (parsed.games.isNotEmpty) {
            collected.addAll(parsed.games.take(maxGames - collected.length));
          } else if (parsed.errors.isNotEmpty) {
            failures.add(parsed.errors.first);
          }
        }
      } on ImportException catch (e) {
        failures.add(e.message);
      } catch (_) {
        failures.add('Could not read a Chess.com archive.');
      }
    }
    if (collected.isEmpty) {
      throw ImportException(
        failures.isNotEmpty
            ? 'No importable Chess.com games were found: ${failures.first}'
            : 'No public games found for "$name".',
      );
    }
    return _annotate(collected, opponentFallback: 'Chess.com');
  }

  List<ChessGame> _annotate(List<ChessGame> games, {required String opponentFallback}) => games
      .map((g) => ChessGame(
            id: g.id,
            headers: {
              ...g.headers,
              if ((g.headers['Event'] ?? '').isEmpty || g.headers['Event'] == 'Gambit') 'Event': opponentFallback,
            },
            startFen: g.startFen,
            moves: g.moves,
            result: g.result,
            createdAt: g.createdAt,
            termination: g.termination,
            timeControl: g.timeControl,
            openingCode: g.openingCode,
            openingName: g.openingName,
            source: g.source,
            pgnSource: g.pgnSource,
            url: g.url,
          ))
      .toList(growable: false);

  Future<String> _getText(
    Uri uri, {
    required Map<String, String> headers,
    required String notFound,
  }) async {
    http.Response response;
    try {
      response = await _client
          .get(uri, headers: {...headers, 'User-Agent': _userAgent})
          .timeout(timeout);
    } on TimeoutException {
      throw ImportException('The request to ${uri.host} timed out. Check your connection and try again.');
    } on SocketException {
      throw ImportException('Could not reach ${uri.host}. Check your internet connection.');
    } on HandshakeException {
      throw ImportException('Could not establish a secure connection to ${uri.host}.');
    } on http.ClientException catch (e) {
      throw ImportException('Network error contacting ${uri.host}: ${e.message}');
    } catch (e) {
      throw ImportException('Could not contact ${uri.host}: $e');
    }
    switch (response.statusCode) {
      case 200:
        return response.body;
      case 404:
        throw ImportException(notFound);
      case 429:
        throw ImportException('${uri.host} is rate limiting requests. Wait a minute and try again.');
      case 401:
      case 403:
        throw ImportException('${uri.host} refused the request (games may be private).');
      default:
        throw ImportException('${uri.host} returned an error (HTTP ${response.statusCode}).');
    }
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
