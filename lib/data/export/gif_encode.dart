import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Encodes raw RGBA frames (row-major, 4 bytes per pixel) into an animated GIF.
///
/// Kept independent of Flutter rendering so it can be unit tested with tiny
/// synthetic frames. The UI layer renders the same [BoardArtist] frames used
/// for PNG sharing into RGBA buffers and passes them here.
Uint8List encodeAnimatedGif({
  required List<Uint8List> rgbaFrames,
  required int width,
  required int height,
  int frameDurationMs = 250,
  int maxColors = 256,
  int repeat = 0,
}) {
  if (rgbaFrames.isEmpty) {
    throw ArgumentError.value(rgbaFrames, 'rgbaFrames', 'At least one frame is required.');
  }
  if (width <= 0 || height <= 0) {
    throw ArgumentError('Frame dimensions must be positive.');
  }
  final expectedLength = width * height * 4;
  for (final frame in rgbaFrames) {
    if (frame.length != expectedLength) {
      throw ArgumentError('Each frame must contain width * height * 4 bytes ($expectedLength).');
    }
  }

  final encoder = img.GifEncoder(
    repeat: repeat,
    numColors: maxColors.clamp(2, 256),
    // Octree quantisation is much faster than the neural quantiser on a phone
    // while remaining good enough for flat chess board colours.
    quantizerType: img.QuantizerType.octree,
    dither: img.DitherKernel.none,
    ditherSerpentine: false,
  );
  // GIF durations are in hundredths of a second.
  final delayCs = (frameDurationMs / 10).round().clamp(2, 1000);
  for (final frame in rgbaFrames) {
    final image = img.Image.fromBytes(
      width: width,
      height: height,
      bytes: frame.buffer,
      bytesOffset: frame.offsetInBytes,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    );
    encoder.addFrame(image, duration: delayCs);
  }
  final bytes = encoder.finish();
  if (bytes == null || bytes.isEmpty) {
    throw StateError('GIF encoding produced no output.');
  }
  return bytes;
}

/// Validates and normalises an RGBA frame buffer.
class FrameBuffer {
  const FrameBuffer({required this.width, required this.height, required this.rgba});

  final int width;
  final int height;
  final Uint8List rgba;

  int get byteLength => rgba.length;
}
