import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/errors.dart';

/// Tiny JSON document abstraction so repositories can be tested in memory and
/// persist to disk through [FileJsonStore].
abstract interface class JsonDocumentStore {
  Future<Map<String, dynamic>?> read(String key);
  Future<void> write(String key, Map<String, dynamic> value);
  Future<void> delete(String key);
}

/// In-memory store for tests and previews.
class MemoryJsonStore implements JsonDocumentStore {
  final Map<String, String> _documents = {};
  int writes = 0;

  @override
  Future<Map<String, dynamic>?> read(String key) async {
    final raw = _documents[key];
    if (raw == null) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, Map<String, dynamic> value) async {
    writes++;
    _documents[key] = jsonEncode(value);
  }

  @override
  Future<void> delete(String key) async {
    _documents.remove(key);
  }

  /// Simulates corruption of a stored document.
  void corrupt(String key, String raw) => _documents[key] = raw;
}

/// Atomic JSON file store.
///
/// Each key maps to `<documents>/gambit/<key>.json`. Writes go to a temporary
/// file first and are renamed over the destination, so a kill during a write
/// cannot leave a half-written document. A corrupt file is moved aside to
/// `<key>.json.corrupt` and treated as missing instead of crashing the app.
class FileJsonStore implements JsonDocumentStore {
  FileJsonStore({Future<Directory> Function()? directoryProvider, this.suffix = '.json'})
      : _directoryProvider = directoryProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _directoryProvider;
  final String suffix;
  Future<Directory>? _dirFuture;

  static final RegExp _safeKey = RegExp(r'^[a-zA-Z0-9_-]{1,64}$');

  String _checkKey(String key) {
    if (!_safeKey.hasMatch(key)) {
      throw StorageException('Invalid storage key: "$key".');
    }
    return key;
  }

  Future<Directory> _dir() async {
    final existing = _dirFuture;
    if (existing != null) return existing;
    final future = () async {
      final base = await _directoryProvider();
      final dir = Directory('${base.path}${Platform.pathSeparator}gambit');
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    }();
    _dirFuture = future;
    return future;
  }

  Future<File> _fileFor(String key) async {
    final dir = await _dir();
    return File('${dir.path}${Platform.pathSeparator}${_checkKey(key)}$suffix');
  }

  @override
  Future<Map<String, dynamic>?> read(String key) async {
    try {
      final file = await _fileFor(key);
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        await _quarantine(file);
        return null;
      }
      return Map<String, dynamic>.from(decoded);
    } on FileSystemException catch (error) {
      throw StorageException('Could not read "$key": ${error.message}');
    } on FormatException {
      try {
        await _quarantine(await _fileFor(key));
      } catch (_) {
        // Quarantine is best-effort.
      }
      return null;
    }
  }

  Future<void> _quarantine(File file) async {
    if (!await file.exists()) return;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    try {
      await file.rename('${file.path}.corrupt.$stamp');
    } catch (_) {
      try {
        await file.delete();
      } catch (_) {}
    }
  }

  @override
  Future<void> write(String key, Map<String, dynamic> value) async {
    final file = await _fileFor(key);
    final temp = File('${file.path}.tmp');
    try {
      // `flush: true` asks the OS to commit before we rename.
      await temp.writeAsString(jsonEncode(value), flush: true);
      if (await file.exists()) await file.delete();
      await temp.rename(file.path);
    } on FileSystemException catch (error) {
      try {
        if (await temp.exists()) await temp.delete();
      } catch (_) {}
      throw StorageException('Could not save "$key": ${error.message}');
    } on JsonUnsupportedObjectError catch (error) {
      throw StorageException('Could not encode "$key": $error');
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      final file = await _fileFor(key);
      if (await file.exists()) await file.delete();
    } on FileSystemException catch (error) {
      throw StorageException('Could not delete "$key": ${error.message}');
    }
  }
}
