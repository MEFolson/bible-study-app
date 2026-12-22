import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'audio_catalog.dart';

const audioDownloadTimeout = Duration(seconds: 20);
const audioIdleTimeout = Duration(seconds: 30);

/// Local copies of chapter MP3 files and timing JSON.
class AudioCache {
  final Directory root;
  final Map<String, Future<void>> _inflight = {};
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
      if (entity is File) {
        try {
          total += await entity.length();
        } catch (_) {}
      }
    }
    return total;
  }

  /// Deletes cached files one by one so a Windows lock on the file being
  /// played does not abort the rest of the clear.
  Future<void> clear() async {
    if (await root.exists()) {
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {
          // Skip files the player still has open.
        }
      }
    }
    try {
      await root.create(recursive: true);
    } catch (_) {}
  }

  Future<void> writeTimings(File dest, String body) async {
    await dest.parent.create(recursive: true);
    final part = File('${dest.path}.part');
    await part.writeAsString(body);
    if (await dest.exists()) {
      try {
        await dest.delete();
      } catch (_) {}
    }
    await part.rename(dest.path);
  }

  /// One download per destination path, even if two callers ask at once.
  Future<void> downloadOnce(
    Uri url,
    File dest, {
    Future<void> Function(Uri url, File dest)? downloader,
  }) {
    final key = dest.path;
    final existing = _inflight[key];
    if (existing != null) return existing;
    final future = () async {
      try {
        if (await dest.exists() && await dest.length() > 0) return;
        await (downloader ?? downloadToFile)(url, dest);
      } finally {
        _inflight.remove(key);
      }
    }();
    _inflight[key] = future;
    return future;
  }

  static String formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

bool isAllowedAudioContentType(String? contentType) {
  if (contentType == null || contentType.trim().isEmpty) return true;
  final type = contentType.split(';').first.trim().toLowerCase();
  return type.startsWith('audio/') || type == 'application/octet-stream';
}

/// Downloads a URL to [dest]. Writes a `.part` file first so a failed transfer
/// never leaves a truncated MP3 that looks cached.
Future<void> downloadToFile(Uri url, File dest) async {
  final client = HttpClient()..connectionTimeout = audioDownloadTimeout;
  try {
    final request = await client.getUrl(url).timeout(audioDownloadTimeout);
    request.headers.set(HttpHeaders.userAgentHeader, 'ZagrosBibleStudy/1.0');
    final response = await request.close().timeout(audioDownloadTimeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('HTTP ${response.statusCode} for $url', uri: url);
    }
    final contentType = response.headers.contentType?.mimeType;
    if (!isAllowedAudioContentType(contentType)) {
      throw HttpException(
        'Unexpected content type $contentType for $url',
        uri: url,
      );
    }
    await dest.parent.create(recursive: true);
    final part = File('${dest.path}.part');
    final sink = part.openWrite();
    var received = 0;
    try {
      await for (final chunk in response.timeout(audioIdleTimeout)) {
        received += chunk.length;
        sink.add(chunk);
      }
      await sink.close();
    } catch (_) {
      await sink.close();
      if (await part.exists()) await part.delete();
      rethrow;
    }
    final expected = response.contentLength;
    if (received <= 0 || (expected >= 0 && received != expected)) {
      if (await part.exists()) await part.delete();
      throw HttpException(
        'Incomplete download for $url ($received of $expected bytes)',
        uri: url,
      );
    }
    if (await dest.exists()) await dest.delete();
    await part.rename(dest.path);
  } finally {
    client.close(force: true);
  }
}

Future<String?> downloadText(Uri url) async {
  final client = HttpClient()..connectionTimeout = audioDownloadTimeout;
  try {
    final request = await client.getUrl(url).timeout(audioDownloadTimeout);
    request.headers.set(HttpHeaders.userAgentHeader, 'ZagrosBibleStudy/1.0');
    final response = await request.close().timeout(audioDownloadTimeout);
    if (response.statusCode == 404) return null;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('HTTP ${response.statusCode} for $url', uri: url);
    }
    return await utf8.decodeStream(response.timeout(audioIdleTimeout));
  } on SocketException {
    return null;
  } on TimeoutException {
    return null;
  } finally {
    client.close(force: true);
  }
}
