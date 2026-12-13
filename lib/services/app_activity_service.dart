import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/song.dart';
import 'app_storage.dart';
import 'audio_service.dart';
import 'notification_service.dart';

class AppActivityService with WidgetsBindingObserver {
  static final AppActivityService _instance = AppActivityService._();
  factory AppActivityService() => _instance;
  AppActivityService._();

  static const _lastActiveDateKey = 'loopin_last_active_date';
  final _storage = AppStorage();
  final _notifications = NotificationService();
  bool _initialized = false;
  Future<void>? _inFlight;

  void initialize() {
    if (_initialized) return;
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);
    _notifications.registerSongTapHandler(_handleNotificationSongTap);
    unawaited(_notifications.consumePendingSongTap());
    unawaited(recordActivity());
  }

  void dispose() {
    if (!_initialized) return;
    WidgetsBinding.instance.removeObserver(this);
    _initialized = false;
  }

  void _handleNotificationSongTap(Song song) {
    unawaited(
      GlobalAudioService().playSong(song).catchError((Object _) {}),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_notifications.consumePendingSongTap());
      unawaited(recordActivity());
    }
  }

  Future<void> recordActivity() {
    return _inFlight ??= _recordActivityOnce().whenComplete(() {
      _inFlight = null;
    });
  }

  Future<void> _recordActivityOnce() async {
    final now = DateTime.now();
    final localDate =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    try {
      await _storage.write(key: _lastActiveDateKey, value: localDate);
    } catch (_) {}

    if (!_notifications.isSupported) return;
    // Activity is recorded for analytics only. Do not cancel reminders
    // when the user opens the app; daily alarms are independent of usage.
    if (await _notifications.isDailyRemindersEnabled()) {
      final granted = await _notifications.requestPermissionOnce();
      if (granted) {
        await _notifications.scheduleNextDayReminder();
      }
    }
  }
}
