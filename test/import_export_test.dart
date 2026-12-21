import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/core/errors.dart';
import 'package:gambit/data/export/gif_encode.dart';
import 'package:gambit/data/import/online_import.dart';
import 'package:gambit/ui/services/board_exporter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;

const _lichessPgn = '''
[Event "Gambit"]
[Site "https://lichess.org/abc"]
[White "Alice"]
[Black "Bob"]
[Result "1-0"]
[ECO "C20"]
[Opening "King's Pawn Game"]

1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 1-0

[Event "Rated Blitz game"]
[Site "https://lichess.org/def"]
[White "Carol"]
[Black "Dave"]
[Result "1/2-1/2"]

1. d4 d5 2. c4 e6 1/2-1/2
''';

String _chesscomPgn(String white, String black, String event) => '''
[Event "$event"]
[Site "https://www.chess.com/game/live/1"]
[White "$white"]
[Black "$black"]
[Result "1-0"]

1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7# 1-0
''';

void main() {
  group('OnlineImportService validation', () {
    test('username validators and profile URIs', () {
      expect(OnlineImportService.validateUsername('Magnus'), isNull);
      expect(OnlineImportService.validateUsername('  hikaru_1 '), isNull);
      expect(OnlineImportService.validateUsername('a-b'), isNull);
      expect(OnlineImportService.validateUsername(''), 'Enter a username.');
      expect(OnlineImportService.validateUsername('   '), 'Enter a username.');
      expect(OnlineImportService.validateUsername('a'), contains('2–50'));
      expect(OnlineImportService.validateUsername('a b'), isNotNull);
      expect(OnlineImportService.validateUsername('a' * 51), contains('2–50'));
      expect(OnlineImportService.isValidLichessUsername('Magnus'), isTrue);
      expect(OnlineImportService.isValidLichessUsername('a' * 30), isTrue);
      expect(OnlineImportService.isValidLichessUsername('a' * 31), isFalse);
      expect(OnlineImportService.isValidLichessUsername('bad name'), isFalse);
      expect(OnlineImportService.isValidChesscomUsername('a' * 50), isTrue);
      expect(OnlineImportService.isValidChesscomUsername('a' * 51), isFalse);
      expect(
        OnlineImportService.lichessProfileUri('Magnus').toString(),
        'https://lichess.org/@/Magnus',
      );
      expect(
        OnlineImportService.chesscomProfileUri('Magnus').toString(),
        'https://chess.com/member/Magnus',
      );
    });

    test('rejects invalid usernames before making any request', () async {
      var requested = 0;
      final service = OnlineImportService(
        client: MockClient((request) async {
          requested++;
          return http.Response('should not be called', 200);
        }),
      );
      await expectLater(service.importLichess('bad name'), throwsA(isA<ImportException>()));
      await expectLater(service.importChesscom(''), throwsA(isA<ImportException>()));
      expect(requested, 0);
      service.dispose();
    });
  });

  group('OnlineImportService Lichess', () {
    test('requests the PGN endpoint and maps headers, source and clocks', () async {
      late http.Request captured;
      final service = OnlineImportService(
        client: MockClient((request) async {
          captured = request;
          return http.Response(_lichessPgn, 200);
        }),
      );
      final games = await service.importLichess('Magnus', maxGames: 99);
      expect(captured.method, 'GET');
      expect(captured.url.scheme, 'https');
      expect(captured.url.host, 'lichess.org');
      expect(captured.url.path, '/api/games/user/Magnus');
      expect(captured.url.queryParameters['max'], '50', reason: 'clamped to 50');
      expect(captured.url.queryParameters['clocks'], 'true');
      expect(captured.url.queryParameters['evals'], 'false');
      expect(captured.url.queryParameters['opening'], 'true');
      expect(captured.url.queryParameters['moves'], 'true');
      expect(captured.url.queryParameters['tags'], 'true');
      expect(captured.url.queryParameters['pgnInJson'], 'false');
      expect(captured.headers['Accept'], 'application/x-chess-pgn');
      expect(captured.headers['User-Agent'], contains('GambitChess'));

      expect(games, hasLength(2));
      expect(games[0].headers['Event'], 'Lichess', reason: 'placeholder Event replaced');
      expect(games[0].source, 'lichess');
      expect(games[0].pgnSource, 'lichess');
      expect(games[0].white, 'Alice');
      expect(games[0].result.pgn, '1-0');
      expect(games[0].openingCode, 'C20');
      expect(games[0].moves.map((m) => m.san).toList(), ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6']);
      expect(games[1].headers['Event'], 'Rated Blitz game', reason: 'real event preserved');
      expect(games[1].source, 'lichess');
      expect(games[1].result.pgn, '1/2-1/2');

      // maxGames is clamped up to at least 1.
      await service.importLichess('Magnus', maxGames: 0);
      expect(captured.url.queryParameters['max'], '1');
      await service.importLichess('Magnus', maxGames: 15);
      expect(captured.url.queryParameters['max'], '15');
    });

    test('maps HTTP and network failures to friendly ImportExceptions', () async {
      Future<String> messageFor(Future<http.Response> Function(http.Request) handler) async {
        final service = OnlineImportService(client: MockClient((request) => handler(request)));
        try {
          await service.importLichess('Magnus');
          fail('expected ImportException');
        } on ImportException catch (e) {
          return e.message;
        }
      }

      expect(
        await messageFor((_) async => http.Response('not found', 404)),
        contains('No Lichess account named "Magnus"'),
      );
      expect(
        await messageFor((_) async => http.Response('slow down', 429)),
        contains('rate limiting'),
      );
      expect(
        await messageFor((_) async => http.Response('forbidden', 403)),
        contains('refused the request'),
      );
      expect(
        await messageFor((_) async => http.Response('unauthorized', 401)),
        contains('refused the request'),
      );
      expect(
        await messageFor((_) async => http.Response('boom', 500)),
        contains('HTTP 500'),
      );
      expect(
        await messageFor((_) async => throw http.ClientException('connection reset')),
        contains('Network error contacting lichess.org'),
      );
      expect(
        await messageFor((_) async => throw StateError('unexpected')),
        contains('Could not contact lichess.org'),
      );
    });

    test('times out stalled requests', () async {
      final never = Completer<http.Response>();
      final service = OnlineImportService(
        client: MockClient((request) => never.future),
        timeout: const Duration(milliseconds: 20),
      );
      await expectLater(
        service.importLichess('Magnus'),
        throwsA(
          isA<ImportException>().having((e) => e.message, 'message', contains('timed out')),
        ),
      );
      service.dispose();
    });

    test('reports empty or unparseable PGN responses', () async {
      final emptyService = OnlineImportService(
        client: MockClient((_) async => http.Response('   ', 200)),
      );
      await expectLater(
        emptyService.importLichess('Magnus'),
        throwsA(isA<ImportException>()),
      );

      final invalidService = OnlineImportService(
        client: MockClient((_) async => http.Response('[White "A"]\n[Black "B"]\n\n1. e5 Ke3 *', 200)),
      );
      await expectLater(
        invalidService.importLichess('Magnus'),
        throwsA(
          isA<ImportException>().having((e) => e.message, 'message', contains('no importable games')),
        ),
      );
    });
  });

  group('OnlineImportService Chess.com', () {
    test('walks archives newest-first until maxGames is reached', () async {
      final requested = <String>[];
      final service = OnlineImportService(
        client: MockClient((request) async {
          requested.add(request.url.toString());
          if (request.url.path == '/pub/player/magnus/games/archives') {
            return http.Response(
              jsonEncode({
                'archives': [
                  'https://api.chess.com/pub/player/magnus/games/2024/01',
                  'https://api.chess.com/pub/player/magnus/games/2024/02',
                  'http://insecure.example/games',
                  'https://evil.example.com/games',
                ],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/2024/02')) {
            return http.Response(
              jsonEncode({
                'games': [
                  {'pgn': _chesscomPgn('Jan', 'Old', 'Gambit')},
                  {'pgn': _chesscomPgn('Feb', 'New', 'Gambit')},
                ],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/2024/01')) {
            return http.Response(
              jsonEncode({
                'games': [
                  {'pgn': _chesscomPgn('Jan', 'Old', 'Rated')},
                ],
              }),
              200,
            );
          }
          return http.Response('not found', 404);
        }),
      );

      final games = await service.importChesscom('Magnus', maxGames: 2);
      // Newest month, newest game first; stops before reading the older archive.
      expect(games, hasLength(2));
      expect(games[0].white, 'Feb');
      expect(games[0].black, 'New');
      expect(games[1].white, 'Jan');
      expect(games[1].black, 'Old');
      expect(games.every((g) => g.source == 'chesscom' && g.pgnSource == 'chesscom'), isTrue);
      expect(games.every((g) => g.headers['Event'] == 'Chess.com'), isTrue);
      expect(requested, hasLength(2), reason: 'archive list + newest archive only');
      expect(requested[0], 'https://api.chess.com/pub/player/magnus/games/archives');

      // Without a limit small enough to stop early it reads both months.
      requested.clear();
      final all = await service.importChesscom('Magnus', maxGames: 10);
      expect(all.map((g) => g.white).toList(), ['Feb', 'Jan', 'Jan']);
      expect(requested, hasLength(3));
    });

    test('preserves real event names and keeps valid games when one is bad', () async {
      final service = OnlineImportService(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/archives')) {
            return http.Response(
              jsonEncode({
                'archives': ['https://api.chess.com/pub/player/tester/games/2024/05'],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'games': [
                {'pgn': _chesscomPgn('A', 'B', 'Rated Bullet')},
                {'pgn': '[Event "Bad"]\n\n1. e5 Ke3 *'},
                {'noPgn': true},
                'not a map',
              ],
            }),
            200,
          );
        }),
      );
      final games = await service.importChesscom('tester');
      expect(games, hasLength(1));
      expect(games.single.headers['Event'], 'Rated Bullet');
      expect(games.single.source, 'chesscom');
    });

    test('maps archive listing and archive failures', () async {
      Future<String> messageFor(
        Future<http.Response> Function(http.Request) handler,
      ) async {
        final service = OnlineImportService(client: MockClient((request) => handler(request)));
        try {
          await service.importChesscom('tester');
          fail('expected ImportException');
        } on ImportException catch (e) {
          return e.message;
        }
      }

      expect(
        await messageFor((_) async => http.Response('nope', 404)),
        contains('No Chess.com account named "tester"'),
      );
      expect(
        await messageFor((_) async => http.Response('not json', 200)),
        contains('unexpected response'),
      );
      expect(
        await messageFor((_) async => http.Response(jsonEncode({'archives': []}), 200)),
        contains('no public games'),
      );
      expect(
        await messageFor((_) async => http.Response(jsonEncode({'archives': 'oops'}), 200)),
        contains('unexpected response'),
      );

      // Every archive fails: the first failure is reported.
      expect(
        await messageFor((request) async {
          if (request.url.path.endsWith('/archives')) {
            return http.Response(
              jsonEncode({
                'archives': [
                  'https://api.chess.com/pub/player/tester/games/2024/01',
                  'https://api.chess.com/pub/player/tester/games/2024/02',
                ],
              }),
              200,
            );
          }
          return http.Response('server error', 500);
        }),
        contains('No importable Chess.com games were found'),
      );

      // Only unsafe archive URLs are skipped -> no games.
      expect(
        await messageFor((_) async => http.Response(
              jsonEncode({
                'archives': ['http://api.chess.com/plain', 'https://evil.test/x'],
              }),
              200,
            )),
        contains('No public games found'),
      );
    });

    test('recovers when one archive fails and another succeeds', () async {
      final service = OnlineImportService(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/archives')) {
            return http.Response(
              jsonEncode({
                'archives': [
                  'https://api.chess.com/pub/player/tester/games/2024/01',
                  'https://api.chess.com/pub/player/tester/games/2024/02',
                ],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/2024/02')) {
            return http.Response('rate limited', 429);
          }
          return http.Response(
            jsonEncode({
              'games': [
                {'pgn': _chesscomPgn('Older', 'Game', 'Casual')},
              ],
            }),
            200,
          );
        }),
      );
      final games = await service.importChesscom('tester');
      expect(games, hasLength(1));
      expect(games.single.white, 'Older');
    });
  });

  group('encodeAnimatedGif', () {
    Uint8List solidFrame(int w, int h, int r, int g, int b) {
      final out = Uint8List(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        out[i * 4] = r;
        out[i * 4 + 1] = g;
        out[i * 4 + 2] = b;
        out[i * 4 + 3] = 255;
      }
      return out;
    }

    test('produces a valid animated GIF with the right dimensions and frames', () {
      final bytes = encodeAnimatedGif(
        rgbaFrames: [
          solidFrame(2, 2, 255, 0, 0),
          solidFrame(2, 2, 0, 0, 255),
        ],
        width: 2,
        height: 2,
        frameDurationMs: 250,
      );
      expect(bytes.length, greaterThan(20));
      expect(String.fromCharCodes(bytes.sublist(0, 6)), 'GIF89a');
      // Logical screen width/height are little-endian shorts at offsets 6..9.
      expect(bytes[6] | (bytes[7] << 8), 2);
      expect(bytes[8] | (bytes[9] << 8), 2);

      final decoded = img.decodeGif(bytes);
      expect(decoded, isNotNull);
      expect(decoded!.width, 2);
      expect(decoded.height, 2);
      expect(decoded.numFrames, 2);
      expect(decoded.frameDuration, 250);
      final first = decoded.frames[0].getPixel(0, 0);
      expect(first.r, greaterThan(200));
      expect(first.b, lessThan(50));
      final second = decoded.frames[1].getPixel(0, 0);
      expect(second.b, greaterThan(200));
      expect(second.r, lessThan(50));
      expect(decoded.frames[1].frameDuration, 250);
    });

    test('single-frame GIF and duration clamping work', () {
      final bytes = encodeAnimatedGif(
        rgbaFrames: [solidFrame(1, 1, 10, 200, 30)],
        width: 1,
        height: 1,
        frameDurationMs: 100,
      );
      final decoded = img.decodeGif(bytes)!;
      expect(decoded.width, 1);
      expect(decoded.height, 1);
      expect(decoded.numFrames, 1);
      final pixel = decoded.getPixel(0, 0);
      expect(pixel.g, greaterThan(150));
      expect(pixel.r, lessThan(80));

      final tinyDelay = encodeAnimatedGif(
        rgbaFrames: [solidFrame(1, 1, 0, 0, 0), solidFrame(1, 1, 255, 255, 255)],
        width: 1,
        height: 1,
        frameDurationMs: 1,
      );
      expect(img.decodeGif(tinyDelay)!.frameDuration, 20, reason: 'minimum delay 2 centiseconds');

      final loud = encodeAnimatedGif(
        rgbaFrames: [solidFrame(1, 1, 0, 0, 0), solidFrame(1, 1, 255, 255, 255)],
        width: 1,
        height: 1,
        frameDurationMs: 999999,
      );
      expect(img.decodeGif(loud)!.frameDuration, 10000);
    });

    test('rejects invalid frame inputs', () {
      expect(
        () => encodeAnimatedGif(rgbaFrames: const [], width: 2, height: 2),
        throwsArgumentError,
      );
      expect(
        () => encodeAnimatedGif(
          rgbaFrames: [solidFrame(2, 2, 1, 2, 3)],
          width: 0,
          height: 2,
        ),
        throwsArgumentError,
      );
      expect(
        () => encodeAnimatedGif(
          rgbaFrames: [solidFrame(2, 2, 1, 2, 3)],
          width: 2,
          height: -1,
        ),
        throwsArgumentError,
      );
      expect(
        () => encodeAnimatedGif(
          rgbaFrames: [Uint8List(15)],
          width: 2,
          height: 2,
        ),
        throwsArgumentError,
      );
      expect(
        () => encodeAnimatedGif(
          rgbaFrames: [solidFrame(2, 2, 1, 2, 3), Uint8List(4)],
          width: 2,
          height: 2,
        ),
        throwsArgumentError,
      );
    });
  });

  group('BoardImageExporter.samplePlies', () {
    test('includes every ply when the game is short enough', () {
      expect(BoardImageExporter.samplePlies(0), [0]);
      expect(BoardImageExporter.samplePlies(-3), [0]);
      expect(BoardImageExporter.samplePlies(1), [0, 1]);
      expect(BoardImageExporter.samplePlies(10), [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
      expect(BoardImageExporter.samplePlies(39, maxFrames: 40), List.generate(40, (i) => i));
      final exactlyOver = BoardImageExporter.samplePlies(40, maxFrames: 40);
      expect(exactlyOver, hasLength(40));
      expect(exactlyOver.first, 0);
      expect(exactlyOver.last, 40);
    });

    test('samples evenly spaced plies including start and end for long games', () {
      final plies = BoardImageExporter.samplePlies(100, maxFrames: 40);
      expect(plies, hasLength(40));
      expect(plies.first, 0);
      expect(plies.last, 100);
      expect(plies, orderedEquals([...plies]..sort()));
      expect(plies.toSet().length, plies.length);
      expect(plies.every((p) => p >= 0 && p <= 100), isTrue);
      // Interior samples are roughly evenly spaced.
      expect(plies[1], inInclusiveRange(2, 4));
      expect(plies[plies.length - 2], inInclusiveRange(96, 98));

      expect(BoardImageExporter.samplePlies(1000, maxFrames: 5), [0, 250, 500, 750, 1000]);
      expect(BoardImageExporter.samplePlies(10, maxFrames: 2), [0, 10]);
      final many = BoardImageExporter.samplePlies(41, maxFrames: 40);
      expect(many.length, lessThanOrEqualTo(40));
      expect(many.first, 0);
      expect(many.last, 41);
      expect(many, orderedEquals([...many]..sort()));
    });
  });
}
