import 'dart:io';

import 'package:test/test.dart';
import 'package:wanomaps_viewer/app/i18n.dart';
import 'package:wanomaps_viewer/app/i18n_id.dart';

void main() {
  test('every tr() text in the app has an Indonesian entry', () {
    // [^'\\\n]: any character but a quote, a backslash or a line break; \\. keeps escapes like \'
    final lit = RegExp(r"'((?:[^'\\\n]|\\.)*)'");
    final call = RegExp(r"\btrf?\(((?:\s*'(?:[^'\\\n]|\\.)*')+)\s*[,)]");
    final missing = <String>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final m in call.allMatches(f.readAsStringSync())) {
        final key = lit.allMatches(m.group(1)!).map((x) => x.group(1)!).join().replaceAll(r"\'", "'").replaceAll(r'\$', r'$');
        if (!kIndonesian.containsKey(key)) missing.add('${f.path}: $key');
      }
    }
    expect(missing, isEmpty);
  });

  test('tr falls back to English and fills values', () {
    appLanguage = 'en';
    expect(tr('Settings'), 'Settings');
    appLanguage = 'id';
    expect(tr('Settings'), 'Pengaturan');
    expect(tr('Some text with no entry'), 'Some text with no entry');
    expect(trf('{n} layers', {'n': 3}), '3 layer');
    appLanguage = 'en';
  });
}
