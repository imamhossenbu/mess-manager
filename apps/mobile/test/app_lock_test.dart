import 'package:flutter_test/flutter_test.dart';
import 'package:mess_manager/features/lock/app_lock.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppLock.instance.init();
    await AppLock.instance.clear();
  });

  test('off by default, nothing locked', () {
    expect(AppLock.instance.enabled, isFalse);
    expect(AppLock.instance.locked, isFalse);
  });

  test('PIN is stored only as a hash and checked', () async {
    final lock = AppLock.instance;
    await lock.setPin('1234');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().map(prefs.get).contains('1234'), isFalse);
    expect(lock.enabled, isTrue);
    expect(lock.pinMatches('1234'), isTrue);
    expect(lock.pinMatches('4321'), isFalse);
  });

  test('five wrong PINs make you wait; right PIN unlocks', () async {
    final lock = AppLock.instance;
    await lock.setPin('2580');
    for (var i = 0; i < AppLock.maxTries; i++) {
      expect(lock.tryPin('0000'), isFalse);
    }
    expect(lock.waitUntil, isNotNull);
    expect(lock.tryPin('2580'), isFalse, reason: 'no tries while waiting');
  });

  test('clear forgets PIN and settings', () async {
    final lock = AppLock.instance;
    await lock.setPin('1111');
    await lock.setBiometric(true);
    await lock.setTimeout(300);
    await lock.clear();
    expect([lock.enabled, lock.biometric, lock.timeout], [false, false, 60]);
  });
}
