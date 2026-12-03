import 'dart:async';

import 'auth_service.dart';

class AppUpdateInfo {
  final bool updateAvailable;
  final String title;
  final String shortDescription;
  final String detailedDescription;
  final String apkUrl;
  final bool apkAvailable;

  const AppUpdateInfo({
    required this.updateAvailable,
    required this.title,
    required this.shortDescription,
    required this.detailedDescription,
    required this.apkUrl,
    required this.apkAvailable,
  });

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) => AppUpdateInfo(
    updateAvailable: json['update_available'] == true,
    title: json['title']?.toString().trim() ?? '',
    shortDescription: json['short_description']?.toString().trim() ?? '',
    detailedDescription: json['detailed_description']?.toString().trim() ?? '',
    apkUrl: json['apk_url']?.toString().trim() ?? '',
    apkAvailable: json['apk_available'] == true,
  );
}

/// Fetches the admin-configured update notice once per app launch so the
/// splash screen can prefetch it and HomePage can display the modal on restart.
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

  Future<AppUpdateInfo?> _fetch() async {
    try {
      final data = await _api
          .get('/catalog/app-update/', authenticated: false)
          .timeout(const Duration(seconds: 6));
      final info = AppUpdateInfo.fromJson(Map<String, dynamic>.from(data));
      _checkedThisLaunch = true;
      _pendingUpdate = info.updateAvailable ? info : null;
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
