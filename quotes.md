# Loopin — Music Quotes & Daily Notifications

## 1. Overview

We are implementing two features in the original Loopin Flutter application:

1. Display music-related quotes on the home screen.
2. Send a local notification when the user has not opened Loopin during the day.

Both features will work without requiring changes to the Django backend.

---

## 2. Music Quotes API

### Recommended API: ZenQuotes

Website: https://zenquotes.io/

Documentation: https://docs.zenquotes.io/zenquotes-documentation/

Example request:

```http
GET https://zenquotes.io/api/quotes/?keyword=music
```

The API provides quotes with their authors. Use its keyword filtering to discover music-related quotes.

**Important:** Keyword filtering does not guarantee that every result is music-related. Validate the returned content before displaying it.

### Implementation

1. Create a `MusicQuoteService`.
2. Fetch a batch of quotes from ZenQuotes.
3. Parse the quote and author.
4. Filter invalid or irrelevant results.
5. Cache the results locally using SharedPreferences.
6. Display a cached quote on the home screen.
7. Refresh the cache at most once every 24 hours.
8. Use bundled fallback quotes if the API fails.

### Example response

```json
[
  {
    "q": "Where words fail, music speaks.",
    "a": "Hans Christian Andersen"
  }
]
```

### Flutter model

```dart
class MusicQuote {
  final String quote;
  final String author;

  const MusicQuote({
    required this.quote,
    required this.author,
  });

  factory MusicQuote.fromJson(Map<String, dynamic> json) {
    return MusicQuote(
      quote: json['q'] ?? '',
      author: json['a'] ?? 'Unknown',
    );
  }
}
```

### Required packages

```yaml
dependencies:
  http: ^1.6.0
  shared_preferences: ^2.5.0
```

Use versions compatible with the existing project's dependency constraints.

### Home screen

Display the quote in a compact card:

```text
"Where words fail, music speaks."

        — Hans Christian Andersen
```

Show cached content immediately without waiting for the API.

Include appropriate ZenQuotes attribution and follow its usage and licensing requirements.

---

## 3. Daily Comeback Notifications

### Flutter package

Package: `flutter_local_notifications`

Documentation: https://pub.dev/packages/flutter_local_notifications

Additional package:

```yaml
dependencies:
  flutter_local_notifications: ^<compatible-version>
  timezone: ^<compatible-version>
```

### Notification messages

Store notification sentences directly inside the Flutter application.

Example:

```dart
class ComebackMessages {
  static const messages = [
    "Your next favourite song is waiting for you.",
    "The music hasn't stopped. Come back to Loopin.",
    "A little music can make your day better.",
    "Ready to discover something new today?",
    "Your playlist is waiting for you.",
    "Good music deserves another listen.",
  ];
}
```

Select a random message when scheduling a reminder. Avoid repeating the previous message when possible.

### Notification behaviour

Default reminder time: 8:00 PM local time.

1. Request notification permission.
2. Schedule a one-time notification for the next day.
3. When the user opens Loopin, record today's activity.
4. Cancel the pending notification.
5. Schedule the next day's notification.
6. If the user does not open Loopin, the scheduled notification is delivered.

Use a stable notification ID so reminders can be updated or cancelled without creating duplicates.

### Example notification

**Title:** Loopin misses you 🎧

**Message:** Your next favourite song is waiting for you.

### Activity tracking

Use Flutter's `WidgetsBindingObserver` to detect when the app enters the foreground.

Record the last active local date when:

- The app initially launches.
- The app resumes from the background.

On every activity event:

- Save today's date.
- Cancel the pending comeback notification.
- Schedule a new reminder for the next day.

Do not rely on a background service to continuously monitor whether the app is being used.

### Android configuration

For Android 13 and newer, request notification permission:

```xml
<uses-permission
    android:name="android.permission.POST_NOTIFICATIONS" />
```

Follow the plugin's Android setup instructions for scheduled notifications and reboot handling.

### iOS configuration

Request notification authorization for alerts and sounds. Handle denied permissions without repeatedly prompting the user.

---

## 4. Suggested File Structure

Add the following files to the existing Loopin Flutter project:

```text
lib/
  services/
    music_quote_service.dart
    notification_service.dart
    app_activity_service.dart

  models/
    music_quote.dart

  data/
    comeback_messages.dart
    fallback_music_quotes.dart
```

Responsibilities:

| File | Purpose |
|---|---|
| `music_quote_service.dart` | Fetch and cache music quotes |
| `music_quote.dart` | Quote model |
| `fallback_music_quotes.dart` | Offline quote collection |
| `notification_service.dart` | Schedule and cancel notifications |
| `app_activity_service.dart` | Track app foreground activity |
| `comeback_messages.dart` | Bundled notification messages |

---

## 5. Implementation Checklist

- [ ] Add required Flutter packages.
- [ ] Implement ZenQuotes API integration.
- [ ] Create music quote model.
- [ ] Implement local quote caching.
- [ ] Add fallback music quotes.
- [ ] Integrate quote card into Loopin home screen.
- [ ] Implement local notification service.
- [ ] Add bundled comeback messages.
- [ ] Implement app activity tracking.
- [ ] Schedule next-day reminders.
- [ ] Cancel reminders when the user opens the app.
- [ ] Add notification settings.
- [ ] Test Android and iOS devices.

---

## 6. Final Architecture

```text
LOOPIN FLUTTER APP
       |
       +----------------------+
       |                      |
       v                      v
  MUSIC QUOTES           NOTIFICATIONS
       |                      |
       v                      v
  ZenQuotes API         Bundled Messages
       |                      |
       v                      v
  Local Cache           Local Notification
       |                      |
       v                      v
  Home Screen           Android / iOS
```

**Important:** No Django backend changes are required. Quotes are fetched from the external API, while notification messages and scheduling are handled locally by the Flutter application.