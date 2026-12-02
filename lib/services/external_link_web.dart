import 'package:web/web.dart' as web;

Future<bool> openExternalUrlPlatform(String url) async {
  try {
    web.window.open(url, '_blank');
    return true;
  } catch (_) {
    return false;
  }
}
