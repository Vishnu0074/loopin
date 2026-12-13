import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';

import '../data/comeback_messages.dart';
import '../models/song.dart';
import 'app_storage.dart';
import 'auth_service.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._();
  factory NotificationService() => _instance;
  NotificationService._();

  static const _channel = MethodChannel('com.example.loopin/notifications');
  static const _enabledKey = 'loopin_daily_reminders_enabled';
  static const _promptedKey = 'loopin_notification_permission_prompted';
  static const _lastMessageKey = 'loopin_last_comeback_message';
  static const _songPoolKey = 'loopin_comeback_song_pool';
  static const _title = 'Loopin misses you ♡ˎˊ˗';
  static const _namedReminderTitles = [
    'Loopin misses you {name}♡ˎˊ˗',
    'I love when you listen, {name} ᴖ̈',
    'Your music misses you, {name} ᢉ𐭩',
    'One more song, {name}? .☘︎ ݁˖',
  ];
  static const _anonymousReminderTitles = [
    _title,
    'I love when you listen',
    'Your music misses you',
    'One more song?',
  ];
  static const _reminderSlots = [
    (5201, 10), // 10:00 AM
    (5202, 14), // 2:00 PM
    (5204, 20), // 8:00 PM
    (5203, 22), // 10:00 PM
  ];

  final _storage = AppStorage();
  void Function(Song song)? _songTapHandler;
  bool _methodHandlerAttached = false;

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @visibleForTesting
  static String reminderTitleForUser(String? name, {int variant = 0}) {
    final normalizedVariant = variant % _namedReminderTitles.length;
    final cleanName = name?.trim() ?? '';
    if (cleanName.isEmpty) {
      return _anonymousReminderTitles[normalizedVariant];
    }
    return _namedReminderTitles[normalizedVariant].replaceAll(
      '{name}',
      cleanName,
    );
  }

  void registerSongTapHandler(void Function(Song song) onTap) {
    _songTapHandler = onTap;
    if (!isSupported || _methodHandlerAttached) return;
    _methodHandlerAttached = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSongTapped') {
        _dispatchSongJson(call.arguments?.toString());
      }
    });
  }

  Future<void> consumePendingSongTap() async {
    if (!isSupported) return;
    try {
      final raw = await _channel.invokeMethod<String>('consumePendingSong');
      _dispatchSongJson(raw);
    } catch (_) {}
  }

  void _dispatchSongJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final song = Song.fromJson(Map<String, dynamic>.from(decoded));
        if (song.id.isNotEmpty) {
          _songTapHandler?.call(song);
        }
      }
    } catch (_) {}
  }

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

  Future<List<Song>> _loadLocalSongPool() async {
    try {
      final raw = await _storage.read(key: _songPoolKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((item) => Song.fromJson(Map<String, dynamic>.from(item)))
          .where((s) => s.id.isNotEmpty && s.title.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> scheduleNextDayReminder() async {
    if (!isSupported) return;
    if (!await isDailyRemindersEnabled()) return;
    if (!await hasPermission()) return;

    final now = DateTime.now();
    String? previous;
    try {
      previous = await _storage.read(key: _lastMessageKey);
    } catch (_) {}

    final random = Random();
    final localSongs = await _loadLocalSongPool();
    final suggestedSong = localSongs.isNotEmpty
        ? localSongs[random.nextInt(localSongs.length)]
        : null;
    final userName = await AuthService().notificationName();
    final titleVariants = List<int>.generate(
      _namedReminderTitles.length,
      (index) => index,
    )..shuffle(random);
    var titleVariantIndex = 0;

    final usedMessages = <String>{};
    String? lastPicked;

    for (var i = 0; i < _reminderSlots.length; i++) {
      final slot = _reminderSlots[i];
      final slotId = slot.$1;
      final hour = slot.$2;
      var triggerAt = DateTime(now.year, now.month, now.day, hour, 0);
      // Keep each daily slot scheduled at its next occurrence. Opening Loopin
      // must never cancel a reminder that is still due later today.
      if (!triggerAt.isAfter(now)) {
        triggerAt = triggerAt.add(const Duration(days: 1));
      }

      // The 2 PM slot can suggest a local song; other slots use comeback nudges.
      final useSongSlot = i == 1 && suggestedSong != null;
      final title = useSongSlot
          ? 'Tap to play 🎵'
          : reminderTitleForUser(
              userName,
              variant: titleVariants[
                titleVariantIndex++ % titleVariants.length
              ],
            );
      final body = useSongSlot
          ? ComebackMessages.songPrompt(suggestedSong, now.day + i)
          : ComebackMessages.pickNext(previous, exclude: usedMessages);
      final songJson = useSongSlot ? jsonEncode(suggestedSong.toJson()) : null;

      usedMessages.add(body);
      if (!useSongSlot) {
        lastPicked = body;
      }

      try {
        await _channel.invokeMethod<bool>('scheduleComeback', {
          'slotId': slotId,
          'triggerAtMs': triggerAt.millisecondsSinceEpoch,
          'title': title,
          'body': body,
          if (songJson != null) 'songJson': songJson,
        });
      } catch (_) {}
    }

    if (lastPicked != null) {
      try {
        await _storage.write(key: _lastMessageKey, value: lastPicked);
      } catch (_) {}
    }
  }
}
