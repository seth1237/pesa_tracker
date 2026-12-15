import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'auth.dart';
import 'db.dart';

const _channel = MethodChannel('pesa/updater');

class AppRelease {
  final String version;
  final int versionCode;
  final String url;
  final String? sha256;
  final int? size;
  final String? notes;

  const AppRelease({
    required this.version,
    required this.versionCode,
    required this.url,
    this.sha256,
    this.size,
    this.notes,
  });

  factory AppRelease.fromJson(Map<String, dynamic> j) => AppRelease(
        version: '${j['version'] ?? ''}',
        versionCode: (j['versionCode'] as num?)?.toInt() ?? 0,
        url: '${j['url'] ?? ''}',
        sha256: j['sha256'] == null || '${j['sha256']}'.isEmpty
            ? null
            : '${j['sha256']}'.toLowerCase(),
        size: (j['size'] as num?)?.toInt(),
        notes: j['notes'] == null ? null : '${j['notes']}',
      );

  bool get isValid =>
      version.isNotEmpty && versionCode > 0 && url.startsWith('http');
}

class UpdateCheck {
  final PackageInfo current;
  final AppRelease? latest;
  final bool updateAvailable;

  const UpdateCheck({
    required this.current,
    required this.latest,
    required this.updateAvailable,
  });
}

Future<PackageInfo> currentPackageInfo() => PackageInfo.fromPlatform();

Future<AppRelease?> fetchLatestRelease(Store store) async {
  final session = await loadSession(store);
  final base = normalizeServerUrl(
    session?.url.isNotEmpty == true ? session!.url : defaultServerUrl,
  );
  final res = await http
      .get(Uri.parse('$base/app/version'))
      .timeout(const Duration(seconds: 12));
  if (res.statusCode != 200) return null;
  final body = jsonDecode(res.body);
  if (body is! Map<String, dynamic>) return null;
  final release = AppRelease.fromJson(body);
  return release.isValid ? release : null;
}

Future<UpdateCheck> checkForUpdate(Store store) async {
  final info = await currentPackageInfo();
  final latest = await fetchLatestRelease(store);
  final currentCode = int.tryParse(info.buildNumber) ?? 0;
  final available =
      latest != null && latest.versionCode > currentCode && latest.isValid;
  return UpdateCheck(
    current: info,
    latest: latest,
    updateAvailable: available,
  );
}

/// Downloads [release] into app cache and returns the local APK file.
Future<File> downloadRelease(
  AppRelease release, {
  void Function(int received, int? total)? onProgress,
}) async {
  final dir = await getTemporaryDirectory();
  final updates = Directory(p.join(dir.path, 'updates'));
  if (!await updates.exists()) await updates.create(recursive: true);
  final out = File(p.join(updates.path, 'elevate-${release.version}.apk'));
  if (await out.exists()) await out.delete();

  final client = http.Client();
  try {
    final req = http.Request('GET', Uri.parse(release.url));
    final res = await client.send(req).timeout(const Duration(minutes: 5));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Download failed (${res.statusCode})');
    }
    final total = res.contentLength ?? release.size;
    final sink = out.openWrite();
    var received = 0;
    await for (final chunk in res.stream) {
      sink.add(chunk);
      received += chunk.length;
      onProgress?.call(received, total);
    }
    await sink.close();
    if (release.sha256 != null && release.sha256!.isNotEmpty) {
      final got = (await sha256.bind(out.openRead()).first).toString();
      if (got != release.sha256) {
        await out.delete();
        throw Exception('APK checksum mismatch — download aborted.');
      }
    }
    return out;
  } finally {
    client.close();
  }
}

Future<bool> canInstallPackages() async {
  if (!Platform.isAndroid) return false;
  final ok = await _channel.invokeMethod<bool>('canInstall');
  return ok ?? false;
}

Future<void> openInstallPermissionSettings() async {
  if (!Platform.isAndroid) return;
  await _channel.invokeMethod<void>('openInstallPermission');
}

Future<void> installApkFile(File apk) async {
  if (!Platform.isAndroid) {
    throw Exception('Updates are only supported on Android.');
  }
  if (!await canInstallPackages()) {
    await openInstallPermissionSettings();
    throw Exception(
      'Allow Elevate to install updates, then tap Install again.',
    );
  }
  await _channel.invokeMethod<void>('installApk', apk.path);
}
