import 'package:flutter/services.dart';

import '../app/i18n.dart';

const _voice = MethodChannel('wanomaps/voice');

/// Speaks [text] with the phone's text-to-speech engine, in the app language. Sentences queue.
Future<void> speak(String text) async {
  try {
    await _voice.invokeMethod<void>('speak', {'text': text, 'lang': appLanguage == 'id' ? 'id-ID' : 'en-US'});
  } on Object {
    // no engine (iOS build, tests): guidance stays on screen only
  }
}
