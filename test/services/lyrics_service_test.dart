import 'package:flutter_test/flutter_test.dart';
import 'package:loopin/services/lyrics_service.dart';

void main() {
  group('LyricsService.parseTtml', () {
    test('groups timed syllables into a line and keeps paragraph start time', () {
      const ttml = '''
<tt xmlns="http://www.w3.org/ns/ttml">
  <body><div>
    <p begin="00:00:18.234" end="00:00:21.891">
      <span begin="00:00:18.234" end="00:00:18.567">Hello </span>
      <span begin="00:00:18.567" end="00:00:19.000">world!</span>
    </p>
  </div></body>
</tt>
''';
      final lines = LyricsService.parseTtml(ttml);
      expect(lines, hasLength(1));
      expect(lines.single.text, 'Hello world!');
      expect(lines.single.time, const Duration(seconds: 18, milliseconds: 234));
      expect(lines.single.hasTime, isTrue);
    });

    test('parses minute-second timestamps and sorts paragraphs', () {
      const ttml = '''
<tt><body>
  <p begin="01:23.45">Second</p>
  <p begin="00:03.000">First</p>
</body></tt>
''';
      final lines = LyricsService.parseTtml(ttml);
      expect(lines.map((line) => line.text), ['First', 'Second']);
      expect(lines.last.time, const Duration(minutes: 1, seconds: 23, milliseconds: 450));
    });

    test('returns empty for empty or unsupported TTML', () {
      expect(LyricsService.parseTtml(''), isEmpty);
      expect(LyricsService.parseTtml('<tt><body><div /></body></tt>'), isEmpty);
    });
  });
}
