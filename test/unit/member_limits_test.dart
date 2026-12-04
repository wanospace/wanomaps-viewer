import 'package:flutter_test/flutter_test.dart';
import 'package:wanomaps_viewer/account/account.dart';
import 'package:wanomaps_viewer/account/account_screen.dart' show passwordProblem;

void main() {
  test('guests keep the first two PDF/WMP files by import time; nothing is dropped', () {
    final open = openableForGuest({
      'p:new': DateTime(2026, 12, 3),
      'o:old-pdf': DateTime(2026, 1, 1),
      'p:mid': DateTime(2026, 6, 1),
    });
    expect(open, {'o:old-pdf', 'p:mid'});
  });

  test('guests may add until the limit, members always', skip: !kMemberLimits ? 'member limits are switched off' : null, () {
    const guest = AccountState(available: true);
    expect(canAddLimitedFile(guest, 0), isTrue);
    expect(canAddLimitedFile(guest, 1), isTrue);
    expect(canAddLimitedFile(guest, 2), isFalse);
  });

  test('member-only features', skip: !kMemberLimits ? 'member limits are switched off' : null, () {
    expect(isMemberFeature('firms'), isTrue);
    expect(isMemberFeature('topo'), isTrue);
    expect(isMemberFeature('osm'), isFalse);
  });

  test('new passwords need 8+ characters with letters and digits', () {
    expect(passwordProblem('abc123'), isNotNull);
    expect(passwordProblem('abcdefgh'), isNotNull);
    expect(passwordProblem('12345678'), isNotNull);
    expect(passwordProblem('kebun2026'), isNull);
  });
}
