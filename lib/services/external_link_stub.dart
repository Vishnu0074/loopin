import 'package:flutter/services.dart';

const _channel = MethodChannel('com.example.loopin/external_links');

Future<bool> openExternalUrlPlatform(String url) async {
  try {
    final launched = await _channel.invokeMethod<bool>('openUrl', {'url': url});
    return launched == true;
  } catch (_) {
    return false;
  }
}
