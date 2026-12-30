import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../models/song.dart';
import 'app_storage.dart';
import 'notification_service.dart';

class ScheduledNotificationItem {
  final String id;
  final String title;
  final String subtitle;
  final String details;
  final DateTime scheduledAt;
  final Song? song;

  const ScheduledNotificationItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.details,
    required this.scheduledAt,
    this.song,
  });

  int get slotId => 6000 + ((id.hashCode & 0x7fffffff) % 100000);

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'subtitle': subtitle,
    'details': details,
    'scheduled_at': scheduledAt.toIso8601String(),
    if (song != null && song!.id.isNotEmpty) 'song': song!.toJson(),
  };

  static ScheduledNotificationItem? fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString().trim() ?? '';
    final title = json['title']?.toString().trim() ?? '';
    final rawDate = json['scheduled_at']?.toString().trim() ?? '';
    final parsedAt = DateTime.tryParse(rawDate);
    if (id.isEmpty || title.isEmpty || parsedAt == null) return null;

    Song? song;
    final rawSong = json['song'];
    if (rawSong is Map) {
      final parsedSong = Song.fromJson(Map<String, dynamic>.from(rawSong));
      if (parsedSong.id.trim().isNotEmpty &&
          parsedSong.title.trim().isNotEmpty) {
        song = parsedSong;
      }
    }

    return ScheduledNotificationItem(
      id: id,
      title: title,
      subtitle: json['subtitle']?.toString().trim() ?? '',
      details: json['details']?.toString().trim() ?? '',
      scheduledAt: parsedAt,
      song: song,
    );
  }
}

/// Fetches scheduled notifications from GitHub (`notifications.json`) and/or
/// locally stored entries, persists them to device storage, and schedules
/// Android alarms with title, subtitle, details, and optional tap-to-play song.
class ScheduledNotificationService {
  ScheduledNotificationService._();
  static final ScheduledNotificationService _instance =
      ScheduledNotificationService._();
  factory ScheduledNotificationService() => _instance;

  static const _channel = MethodChannel('com.example.loopin/notifications');
  static const _storageKey = 'loopin_scheduled_notifications_v1';
  static const _notificationsUrl = String.fromEnvironment(
    'LOOPIN_NOTIFICATIONS_URL',
    defaultValue:
        'https://raw.githubusercontent.com/Vishnu0074/loopin/master/services/notifications/notifications.json',
  );

  final AppStorage _storage = AppStorage();
  bool _syncedThisLaunch = false;

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<List<ScheduledNotificationItem>> loadStoredNotifications() async {
    try {
      final raw = await _storage.read(key: _storageKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map(
            (e) => ScheduledNotificationItem.fromJson(
              Map<String, dynamic>.from(e),
            ),
          )
          .whereType<ScheduledNotificationItem>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveStoredNotifications(
    List<ScheduledNotificationItem> items,
  ) async {
    await _storage.write(
      key: _storageKey,
      value: jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> storeAndSchedule(ScheduledNotificationItem item) async {
    final existing = await loadStoredNotifications();
    final updated = [
      item,
      ...existing.where((e) => e.id != item.id),
    ];
    await _saveStoredNotifications(updated);
    await _scheduleOnPlatform(item);
  }

  Future<void> cancelNotification(String id) async {
    final existing = await loadStoredNotifications();
    final target = existing.cast<ScheduledNotificationItem?>().firstWhere(
      (e) => e?.id == id,
      orElse: () => null,
    );
    final updated = existing.where((e) => e.id != id).toList();
    await _saveStoredNotifications(updated);
    if (isSupported && target != null) {
      try {
        await _channel.invokeMethod<bool>('cancelCustom', {
          'slotId': target.slotId,
        });
      } catch (_) {}
    }
  }

  Future<void> syncFromRemoteAndSchedule({bool force = false}) async {
    if (_syncedThisLaunch && !force) return;
    _syncedThisLaunch = true;

    final stored = await loadStoredNotifications();
    final byId = <String, ScheduledNotificationItem>{
      for (final item in stored) item.id: item,
    };

    try {
      final response = await http
          .get(Uri.parse(_notificationsUrl))
          .timeout(const Duration(seconds: 6));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        final list = decoded is Map
            ? (decoded['notifications'] as List? ?? const [])
            : (decoded is List ? decoded : const []);
        for (final row in list.whereType<Map>()) {
          final parsed = ScheduledNotificationItem.fromJson(
            Map<String, dynamic>.from(row),
          );
          if (parsed != null) {
            byId[parsed.id] = parsed;
          }
        }
      }
    } catch (_) {
      // Keep previously stored notifications when offline.
    }

    final now = DateTime.now();
    final upcoming = byId.values
        .where((item) => item.scheduledAt.isAfter(now))
        .toList()
      ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));

    await _saveStoredNotifications(upcoming);
    if (!isSupported) return;
    if (!await NotificationService().hasPermission()) return;

    for (final item in upcoming) {
      await _scheduleOnPlatform(item);
    }
  }

  Future<void> _scheduleOnPlatform(ScheduledNotificationItem item) async {
    if (!isSupported) return;
    if (!item.scheduledAt.isAfter(DateTime.now())) return;
    if (!await NotificationService().hasPermission()) return;
    try {
      await _channel.invokeMethod<bool>('scheduleCustom', {
        'slotId': item.slotId,
        'triggerAtMs': item.scheduledAt.millisecondsSinceEpoch,
        'title': item.title,
        'subtitle': item.subtitle,
        'details': item.details,
        if (item.song != null) 'songJson': jsonEncode(item.song!.toJson()),
      });
    } catch (_) {}
  }
}
