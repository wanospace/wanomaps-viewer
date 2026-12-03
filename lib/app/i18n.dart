/// App text in English (default) or Bahasa Indonesia.
///
/// English text is the key: `tr('Settings')` gives "Pengaturan" when Indonesian is chosen and the
/// English text when no translation exists, so a missing entry never hides text. Project content
/// (layer names, attributes, labels, document names) is never translated.
library;

import 'i18n_id.dart';

/// Set by the app root from the settings before each build.
String appLanguage = 'en';

String tr(String en) => appLanguage == 'id' ? (kIndonesian[en] ?? en) : en;

/// Text with values: `trf('{n} layers', {'n': 3})`.
String trf(String en, Map<String, Object?> values) {
  var s = tr(en);
  values.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
  return s;
}
