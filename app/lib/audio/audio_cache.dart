import 'dart:convert';
import 'dart:io';

import 'audio_catalog.dart';

/// Local copies of chapter MP3 files and timing JSON.
class AudioCache {
  final Directory root;
  AudioCache(this.root);

  Future<void> ensureReady() => root.create(recursive: true);

  File audioFile({
    required String versionCode,
    required String bookCode,
    required int chapter,
    String narratorId = defaultBsbNarratorId,
  }) => File(
    '${root.path}${Platform.pathSeparator}${cacheFileName(versionCode: versionCode, bookCode: bookCode, chapter: chapter, narratorId: narratorId)}',
  );

  File timingsFile({
    required String bookCode,
    required int chapter,
    required String narratorId,
  }) => File(
    '${root.path}${Platform.pathSeparator}${timingsCacheFileName(bookCode: bookCode, chapter: chapter, narratorId: narratorId)}',
  );

  Future<File?> existingAudio({
    required String versionCode,
    required String bookCode,
    required int chapter,
    String narratorId = defaultBsbNarratorId,
  }) async {
    final file = audioFile(
      versionCode: versionCode,
      bookCode: bookCode,
      chapter: chapter,
      narratorId: narratorId,
    );
    if (await file.exists() && await file.length() > 0) return file;
    return null;
  }

  Future<int> sizeBytes() async {
    if (!await root.exists()) return 0;
    var total = 0;
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is File) total += await entity.length();
    }
    return total;
  }

  Future<void> clear() async {
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
    await root.create(recursive: true);
  }

  static String formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// Downloads a URL to [dest]. Writes a `.part` file first so a failed transfer
/// never leaves a truncated MP3 that looks cached.
Future<void> downloadToFile(Uri url, File dest) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(url);
    request.headers.set(HttpHeaders.userAgentHeader, 'ZagrosBibleStudy/1.0');
    final response = await request.close();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('HTTP ${response.statusCode} for $url', uri: url);
    }
    await dest.parent.create(recursive: true);
    final part = File('${dest.path}.part');
    final sink = part.openWrite();
    try {
      await response.pipe(sink);
    } catch (_) {
      await sink.close();
      if (await part.exists()) await part.delete();
      rethrow;
    }
    if (await dest.exists()) await dest.delete();
    await part.rename(dest.path);
  } finally {
    client.close(force: true);
  }
}

Future<String?> downloadText(Uri url) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(url);
    request.headers.set(HttpHeaders.userAgentHeader, 'ZagrosBibleStudy/1.0');
    final response = await request.close();
    if (response.statusCode == 404) return null;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('HTTP ${response.statusCode} for $url', uri: url);
    }
    return await utf8.decodeStream(response);
  } on SocketException {
    return null;
  } finally {
    client.close(force: true);
  }
}
