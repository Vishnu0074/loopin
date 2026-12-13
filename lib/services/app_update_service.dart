import 'dart:async';

import 'package:package_info_plus/package_info_plus.dart';

import 'auth_service.dart';

class AppUpdateInfo {
  final bool updateAvailable;
  final String latestVersion;
  final String title;
  final String shortDescription;
  final String detailedDescription;
  final String apkUrl;
  final bool apkAvailable;

  const AppUpdateInfo({
    required this.updateAvailable,
    required this.latestVersion,
    required this.title,
    required this.shortDescription,
    required this.detailedDescription,
    required this.apkUrl,
    required this.apkAvailable,
  });

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) => AppUpdateInfo(
    updateAvailable: json['update_available'] == true,
    latestVersion: json['latest_version']?.toString().trim() ?? '',
    title: json['title']?.toString().trim() ?? '',
    shortDescription: json['short_description']?.toString().trim() ?? '',
    detailedDescription: json['detailed_description']?.toString().trim() ?? '',
    apkUrl: json['apk_url']?.toString().trim() ?? '',
    apkAvailable: json['apk_available'] == true,
  );
}

/// Fetches the admin-configured update notice once per app launch and compares
/// against the installed app version so updated installs do not see the modal.
class AppUpdateService {
  static final AppUpdateService _instance = AppUpdateService._();
  factory AppUpdateService() => _instance;
  AppUpdateService._();

  final _api = AuthService();
  Future<AppUpdateInfo?>? _inFlight;
  AppUpdateInfo? _pendingUpdate;
  bool _checkedThisLaunch = false;
  bool _shownThisLaunch = false;

  Future<AppUpdateInfo?> checkForUpdate() {
    if (_checkedThisLaunch) return Future.value(_pendingUpdate);
    return _inFlight ??= _fetch();
  }

  Future<String> _installedVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final version = info.version.trim();
      final build = info.buildNumber.trim();
      if (version.isEmpty) return '1.0.0+1';
      return build.isNotEmpty ? '$version+$build' : version;
    } catch (_) {
      return '1.0.0+1';
    }
  }

  /// Returns true when [latest] is strictly newer than [current].
  /// Supports `major.minor.patch` with optional `+buildNumber`.
  static bool isNewerVersion(String latest, String current) {
    final cleanLatest = latest.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final cleanCurrent = current.trim().replaceFirst(RegExp(r'^[vV]'), '');
    if (cleanLatest.isEmpty) return true;

    final latestParts = cleanLatest.split('+');
    final currentParts = cleanCurrent.split('+');

    final latestNums = latestParts[0]
        .split('.')
        .map((e) => int.tryParse(e.trim()) ?? 0)
        .toList();
    final currentNums = currentParts[0]
        .split('.')
        .map((e) => int.tryParse(e.trim()) ?? 0)
        .toList();

    final maxLen =
        latestNums.length > currentNums.length ? latestNums.length : currentNums.length;
    for (var i = 0; i < maxLen; i++) {
      final l = i < latestNums.length ? latestNums[i] : 0;
      final c = i < currentNums.length ? currentNums[i] : 0;
      if (l != c) return l > c;
    }

    if (latestParts.length > 1) {
      final lBuild = int.tryParse(latestParts[1].trim()) ?? 0;
      final cBuild = currentParts.length > 1
          ? (int.tryParse(currentParts[1].trim()) ?? 0)
          : 0;
      return lBuild > cBuild;
    }
    return false;
  }

  Future<AppUpdateInfo?> _fetch() async {
    try {
      final results = await Future.wait([
        _api
            .get('/catalog/app-update/', authenticated: false)
            .timeout(const Duration(seconds: 6)),
        _installedVersion(),
      ]);
      final data = results[0] as Map<String, dynamic>;
      final installed = results[1] as String;
      final info = AppUpdateInfo.fromJson(Map<String, dynamic>.from(data));
      _checkedThisLaunch = true;

      final shouldShow = info.updateAvailable &&
          (info.latestVersion.isEmpty ||
              isNewerVersion(info.latestVersion, installed));
      _pendingUpdate = shouldShow ? info : null;
      return _pendingUpdate;
    } catch (_) {
      return null;
    } finally {
      _inFlight = null;
    }
  }

  /// Returns the pending update once per app launch and marks it as shown.
  AppUpdateInfo? consumePendingUpdate() {
    if (_shownThisLaunch) return null;
    final info = _pendingUpdate;
    if (info == null || !info.updateAvailable) return null;
    _shownThisLaunch = true;
    return info;
  }
}
