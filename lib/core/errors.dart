/// Exception hierarchy used across Gambit's domain and data layers.
class GambitException implements Exception {
  const GambitException(this.message);

  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// Thrown before a FEN is ever handed to the engine.
///
/// Stockfish 19 aborts the whole process with a CRITICAL ERROR when it is given
/// an illegal position, so this exception is a hard safety boundary: if it is
/// thrown, nothing was sent to the engine.
class InvalidFenException extends GambitException {
  const InvalidFenException(this.fen, this.code, super.message);

  final String fen;
  final String code;
}

/// Any failure originating from the chess engine (startup, crash, protocol).
class EngineException extends GambitException {
  const EngineException(super.message, {this.fatal = false});

  /// Whether the engine session is unrecoverable without a restart.
  final bool fatal;
}

/// The engine did not answer within the watchdog window.
class EngineTimeoutException extends EngineException {
  const EngineTimeoutException(super.message) : super(fatal: true);
}

/// Import/parse failures that should be shown to the user verbatim.
class ImportException extends GambitException {
  const ImportException(super.message);
}

/// Storage corruption or IO failure.
class StorageException extends GambitException {
  const StorageException(super.message);
}
