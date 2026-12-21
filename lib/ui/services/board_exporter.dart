import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/chess/chess_game.dart';
import '../../domain/review/game_review.dart' show BoardArrow;
import '../../data/export/gif_encode.dart';
import '../board/board_artist.dart';
import '../theme.dart';

/// Renders board snapshots with the same [BoardPainter] used on screen and
/// encodes them as PNG or animated GIF.
class BoardImageExporter {
  const BoardImageExporter();

  /// Captions/labels are drawn outside the board for PNG share cards.
  static const int _cardHeight = 152;

  BoardPaintData _dataFor({
    required Position position,
    required BoardTheme theme,
    required PieceSetStyle pieceSet,
    required bool flipped,
    Move? lastMove,
    List<BoardArrow> arrows = const [],
  }) {
    final checkSquare = position.isCheck ? position.board.kingOf(position.turn) : null;
    final last = lastMove;
    ({Square from, Square to})? lastSquares;
    if (last is NormalMove) {
      lastSquares = (from: last.from, to: last.to);
    }
    return BoardPaintData(
      position: position,
      theme: theme,
      pieceSet: pieceSet,
      flipped: flipped,
      lastMove: lastSquares,
      checkSquare: checkSquare,
      arrows: arrows,
      showCoordinates: true,
    );
  }

  /// Renders a single position as a PNG share card: board, player names,
  /// result and a "Gambit" footer.
  Future<Uint8List> renderPng({
    required String fen,
    required BoardTheme theme,
    required PieceSetStyle pieceSet,
    String white = 'White',
    String black = 'Black',
    String? resultLabel,
    bool flipped = false,
    int boardPixels = 900,
  }) async {
    final position = Chess.fromSetup(Setup.parseFen(fen));
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final boardSide = boardPixels.toDouble();
    final totalHeight = boardSide + _cardHeight;
    final data = _dataFor(position: position, theme: theme, pieceSet: pieceSet, flipped: flipped);

    // Card background.
    canvas.drawRect(Rect.fromLTWH(0, 0, boardSide, totalHeight), Paint()..color = const Color(0xFF151C19));

    // Header.
    _drawText(
      canvas,
      '$white  vs  $black',
      const Offset(24, 18),
      maxWidth: boardSide - 48,
      style: TextStyle(color: const Color(0xFFF2EFE8), fontSize: boardSide * 0.034, fontWeight: FontWeight.w800),
    );
    _drawText(
      canvas,
      resultLabel ?? 'Gambit · offline chess',
      const Offset(24, 62),
      maxWidth: boardSide - 230,
      style: TextStyle(color: const Color(0xFFB8C4BD), fontSize: boardSide * 0.025, fontWeight: FontWeight.w500),
    );
    _drawText(
      canvas,
      '♞ Gambit',
      Offset(boardSide - 200, 58),
      maxWidth: 176,
      align: TextAlign.right,
      style: TextStyle(color: const Color(0xFFD9A441), fontSize: boardSide * 0.026, fontWeight: FontWeight.w800, fontFamily: 'GambitPieces'),
    );

    // Board starts below the header.
    canvas.save();
    canvas.translate(0, _cardHeight - 48);
    BoardPainter(data).paintWithSide(canvas, boardSide);
    canvas.restore();

    final picture = recorder.endRecording();
    final image = await picture.toImage(boardPixels, (boardSide + _cardHeight).round());
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) throw StateError('Could not encode PNG.');
    return bytes.buffer.asUint8List();
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset, {
    required TextStyle style,
    double maxWidth = 1000,
    TextAlign align = TextAlign.left,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
      textAlign: align,
    )..layout(maxWidth: maxWidth);
    painter.paint(canvas, offset);
  }

  /// Picks up to [maxFrames] plies spread across the game, always including
  /// the starting and final position.
  static List<int> samplePlies(int moveCount, {int maxFrames = 40}) {
    if (moveCount <= 0) return const [0];
    final total = moveCount + 1;
    if (total <= maxFrames) return List.generate(total, (i) => i);
    final out = <int>{0, moveCount};
    final step = moveCount / (maxFrames - 1);
    for (var i = 1; i < maxFrames - 1; i++) {
      out.add((i * step).round().clamp(0, moveCount));
    }
    return out.toList()..sort();
  }

  /// Renders an animated GIF of the game (up to [maxFrames] frames of
  /// [pixelSize]×[pixelSize]). Stays at 360 px by default to keep file size and
  /// memory modest on phones.
  Future<Uint8List> renderGif({
    required ChessGame game,
    required BoardTheme theme,
    required PieceSetStyle pieceSet,
    bool flipped = false,
    int pixelSize = 360,
    int frameDelayMs = 420,
    int maxFrames = 40,
  }) async {
    final positions = game.positions();
    final plies = samplePlies(game.moves.length, maxFrames: maxFrames);
    final frames = <Uint8List>[];
    for (final ply in plies) {
      final position = positions[ply];
      Move? lastMove;
      if (ply > 0) {
        final parsed = Move.parse(game.moves[ply - 1].uci);
        if (parsed != null) lastMove = parsed;
      }
      final data = _dataFor(
        position: position,
        theme: theme,
        pieceSet: pieceSet,
        flipped: flipped,
        lastMove: lastMove,
      );
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      BoardPainter(data).paintWithSide(canvas, pixelSize.toDouble());
      final picture = recorder.endRecording();
      final image = await picture.toImage(pixelSize, pixelSize);
      final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      if (raw == null) throw StateError('Could not read board pixels.');
      frames.add(raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes));
    }
    // Hold the final position a little longer so viewers can read the result.
    if (frames.isNotEmpty) frames.add(frames.last);
    if (frames.length > maxFrames + 1) frames.removeRange(maxFrames, frames.length - 1);
    return encodeAnimatedGif(
      rgbaFrames: frames,
      width: pixelSize,
      height: pixelSize,
      frameDurationMs: frameDelayMs,
    );
  }
}

/// Writes export artifacts to the temporary directory and opens the system
/// share sheet.
class ShareService {
  const ShareService();

  Future<String> _writeTemp(String fileName, List<int> bytes) async {
    final dir = await getTemporaryDirectory();
    final folder = io.Directory('${dir.path}${io.Platform.pathSeparator}gambit_share');
    if (!await folder.exists()) await folder.create(recursive: true);
    final file = io.File('${folder.path}${io.Platform.pathSeparator}$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  Future<void> shareBytes({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String? text,
    String? subject,
  }) async {
    final path = await _writeTemp(fileName, bytes);
    await SharePlus.instance.share(ShareParams(
      files: [XFile(path, mimeType: mimeType, name: fileName)],
      text: text,
      subject: subject,
    ));
  }

  Future<void> sharePng({
    required Uint8List bytes,
    required String fileName,
    String? text,
  }) =>
      shareBytes(bytes: bytes, fileName: fileName, mimeType: 'image/png', text: text, subject: 'Gambit chess position');

  Future<void> shareGif({
    required Uint8List bytes,
    required String fileName,
    String? text,
  }) =>
      shareBytes(bytes: bytes, fileName: fileName, mimeType: 'image/gif', text: text, subject: 'Gambit game replay');

  Future<void> sharePgn({required String pgn, required String fileName}) =>
      shareBytes(bytes: Uint8List.fromList(pgn.codeUnits), fileName: fileName, mimeType: 'application/x-chess-pgn', subject: 'Gambit PGN');
}

/// Small helper for drawing sparklines and eval graphs in the UI.
class ChartGeometry {
  static List<Offset> pointsFor(List<double> values, Size size, {required double minValue, required double maxValue}) {
    if (values.isEmpty) return const [];
    final range = math.max(1e-6, maxValue - minValue);
    final dx = values.length <= 1 ? 0.0 : size.width / (values.length - 1);
    return List.generate(values.length, (i) {
      final y = size.height - ((values[i].clamp(minValue, maxValue) - minValue) / range) * size.height;
      return Offset(values.length <= 1 ? size.width / 2 : i * dx, y);
    });
  }
}
