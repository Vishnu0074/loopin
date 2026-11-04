import 'dart:async';
import 'dart:js_util' as js_util;

/// Publishes Loopin's active track to the browser Media Session API.
///
/// macOS reads this metadata from the browser tab and uses it in the system
/// Now Playing controls. This implementation is isolated to Flutter Web.
class MediaSessionService {
  static bool _handlersRegistered = false;
  static Future<void> Function()? _onPlay;
  static Future<void> Function()? _onPause;
  static Future<void> Function()? _onNext;
  static Future<void> Function()? _onPrevious;
  static Future<void> Function(Duration position)? _onSeek;
  static DateTime? _lastPositionUpdate;

  static void update({
    required String title,
    required String artist,
    required String album,
    required String artworkUrl,
    required bool playing,
    required Duration position,
    Duration? duration,
    required Future<void> Function() onPlay,
    required Future<void> Function() onPause,
    required Future<void> Function() onNext,
    required Future<void> Function() onPrevious,
    required Future<void> Function(Duration position) onSeek,
  }) {
    try {
      final navigator = js_util.getProperty<Object?>(js_util.globalThis, 'navigator');
      if (navigator == null) return;
      final session = js_util.getProperty<Object?>(navigator, 'mediaSession');
      if (session == null) return;

      _onPlay = onPlay;
      _onPause = onPause;
      _onNext = onNext;
      _onPrevious = onPrevious;
      _onSeek = onSeek;
      _registerHandlers(session);

      final artwork = artworkUrl.trim().isEmpty
          ? <Object>[]
          : <Object>[
              <String, String>{
                'src': artworkUrl,
                'sizes': '512x512',
              },
            ];
      final metadataInit = js_util.jsify(<String, Object>{
        'title': title,
        'artist': artist,
        'album': album,
        'artwork': artwork,
      });
      final metadataConstructor = js_util.getProperty<Object?>(
        js_util.globalThis,
        'MediaMetadata',
      );
      if (metadataConstructor != null) {
        final metadata = js_util.callConstructor(
          metadataConstructor,
          <Object?>[metadataInit],
        );
        js_util.setProperty(session, 'metadata', metadata);
      }

      js_util.setProperty(session, 'playbackState', playing ? 'playing' : 'paused');

      // Position updates are throttled because browsers do not need a new
      // position state for every audio position event.
      final now = DateTime.now();
      if (_lastPositionUpdate == null ||
          now.difference(_lastPositionUpdate!) >= const Duration(seconds: 1)) {
        final total = duration?.inMilliseconds ?? 0;
        if (total > 0) {
          js_util.callMethod<void>(session, 'setPositionState', <Object?>[
            js_util.jsify(<String, num>{
              'duration': total / 1000,
              'playbackRate': 1,
              'position': (position.inMilliseconds / 1000).clamp(0, total / 1000),
            }),
          ]);
          _lastPositionUpdate = now;
        }
      }
    } catch (_) {
      // Media Session is an enhancement; unsupported browsers must still play.
    }
  }

  static void clear() {
    try {
      final navigator = js_util.getProperty<Object?>(js_util.globalThis, 'navigator');
      final session = navigator == null
          ? null
          : js_util.getProperty<Object?>(navigator, 'mediaSession');
      if (session == null) return;
      js_util.setProperty(session, 'metadata', null);
      js_util.setProperty(session, 'playbackState', 'none');
    } catch (_) {
      // Ignore unsupported or partially implemented Media Session APIs.
    }
  }

  static void _registerHandlers(Object session) {
    if (_handlersRegistered) return;
    _handlersRegistered = true;

    void register(String action, Future<void> Function()? Function() callback) {
      try {
        js_util.callMethod<void>(session, 'setActionHandler', <Object?>[
          action,
          js_util.allowInterop((dynamic details) {
            final actionCallback = callback();
            if (actionCallback != null) {
              unawaited(actionCallback().catchError((Object _) {}));
            } else if (action == 'seekto' && details != null && _onSeek != null) {
              final seconds = js_util.getProperty<num?>(details, 'seekTime');
              if (seconds != null) {
                unawaited(_onSeek!(Duration(milliseconds: (seconds * 1000).round()))
                    .catchError((Object _) {}));
              }
            }
          }),
        ]);
      } catch (_) {
        // Some browsers implement only a subset of media actions.
      }
    }

    register('play', () => _onPlay);
    register('pause', () => _onPause);
    register('nexttrack', () => _onNext);
    register('previoustrack', () => _onPrevious);
    register('seekto', () => null);
  }
}
