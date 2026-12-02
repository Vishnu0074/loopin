import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/loopin_snackbar.dart';
import 'external_link_stub.dart'
    if (dart.library.js_interop) 'external_link_web.dart';

class ExternalLinkService {
  static Future<void> open(BuildContext context, String url) async {
    final launched = await openExternalUrlPlatform(url);
    if (!launched && context.mounted) {
      await Clipboard.setData(ClipboardData(text: url));
      if (context.mounted) {
        LoopinSnackBar.show(context, 'Link copied: $url');
      }
    }
  }
}
