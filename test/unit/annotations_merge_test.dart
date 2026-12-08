import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:wanomaps_viewer/userdata/annotation.dart';

Annotation _pt(String id, {List<String>? photos}) =>
    Annotation(id: id, kind: AnnotationKind.marker, geometryType: 'Point', coordinates: [[117, -1]], photos: photos);

void main() {
  test('per-project markers and drawings merge into one set, photos copied, old file kept', () {
    final root = Directory.systemTemp.createTempSync('wm_merge');
    addTearDown(() => root.deleteSync(recursive: true));
    final projects = p.join(root.path, 'projects');
    final global = p.join(projects, 'global');
    AnnotationStore(global).save([_pt('g1')]);
    final a = p.join(projects, 'uid-a');
    AnnotationStore(a).save([_pt('a1', photos: ['x.jpg']), _pt('g1')]); // g1 already in the global set
    Directory(p.join(a, 'photos')).createSync(recursive: true);
    File(p.join(a, 'photos', 'x.jpg')).writeAsStringSync('photo-a');
    Directory(p.join(global, 'photos')).createSync(recursive: true);
    File(p.join(global, 'photos', 'x.jpg')).writeAsStringSync('another photo'); // same name, other file

    final items = mergeProjectAnnotations(projects, global);
    expect(items.map((e) => e.id), ['g1', 'a1']);
    final a1 = items.last;
    expect(a1.extra['project_uid'], 'uid-a');
    expect(a1.photos, ['x_2.jpg']);
    expect(File(p.join(global, 'photos', 'x_2.jpg')).readAsStringSync(), 'photo-a');
    expect(File(p.join(a, 'annotations.json.merged')).existsSync(), isTrue);
    expect(AnnotationStore(global).load().length, 2);
    // running again changes nothing
    expect(mergeProjectAnnotations(projects, global).length, 2);
  });
}
