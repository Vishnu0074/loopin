import 'dart:math';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';

import 'app_storage.dart';
import 'music_quote_service.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._();
  factory NotificationService() => _instance;
  NotificationService._();

  static const _channel = MethodChannel('com.example.loopin/notifications');
  static const _enabledKey = 'loopin_daily_reminders_enabled';
  static const _promptedKey = 'loopin_notification_permission_prompted';
  static const _lastMessageKey = 'loopin_last_comeback_message';
  static const _title = 'Loopin misses you 🎧';

  final _storage = AppStorage();

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> isDailyRemindersEnabled() async {
    try {
      final raw = await _storage.read(key: _enabledKey);
      if (raw == null) return true;
      return raw == 'true';
    } catch (_) {
      return true;
    }
  }

  Future<bool> hasPermission() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('hasPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestPermissionOnce() async {
    if (!isSupported) return false;
    try {
      if (await hasPermission()) return true;
      final prompted = await _storage.read(key: _promptedKey);
      if (prompted == 'true') return false;
      await _storage.write(key: _promptedKey, value: 'true');
      return await _channel.invokeMethod<bool>('requestPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> setDailyRemindersEnabled(bool enabled) async {
    try {
      await _storage.write(key: _enabledKey, value: enabled.toString());
    } catch (_) {}

    if (!isSupported) return enabled;
    if (!enabled) {
      await cancelPending();
      return false;
    }

    var granted = await hasPermission();
    if (!granted) {
      try {
        await _storage.write(key: _promptedKey, value: 'true');
        granted =
            await _channel.invokeMethod<bool>('requestPermission') ?? false;
      } catch (_) {
        granted = false;
      }
    }
    if (granted) {
      await scheduleNextDayReminder();
    }
    return granted;
  }

  Future<void> cancelPending() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<bool>('cancelComeback');
    } catch (_) {}
  }

  Future<void> scheduleNextDayReminder() async {
    if (!isSupported) return;
    if (!await isDailyRemindersEnabled()) return;
    if (!await hasPermission()) return;

    final now = DateTime.now();
    final nextEightPm = DateTime(now.year, now.month, now.day + 1, 20, 0);
    String? previous;
    try {
      previous = await _storage.read(key: _lastMessageKey);
    } catch (_) {}

    final quotes = await MusicQuoteService().availableQuotes();
    final formatted = quotes
        .map((q) => '“${q.quote}” — ${q.author}')
        .toList();
    final candidates = previous == null || formatted.length <= 1
        ? formatted
        : formatted.where((m) => m != previous).toList();
    final pool = candidates.isEmpty ? formatted : candidates;
    final body = pool[Random().nextInt(pool.length)];
    try {
      await _storage.write(key: _lastMessageKey, value: body);
    } catch (_) {}

    try {
      await _channel.invokeMethod<bool>('scheduleComeback', {
        'triggerAtMs': nextEightPm.millisecondsSinceEpoch,
        'title': _title,
        'body': body,
      });
    } catch (_) {}
  }
}
