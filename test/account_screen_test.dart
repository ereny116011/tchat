import 'package:flutter_test/flutter_test.dart';
import 'package:tchat/screens/account_screen.dart';

void main() {
  group('extractQrCode', () {
    test('düz kodu olduğu gibi alır', () {
      expect(extractQrCode('  abc123  '), 'abc123');
    });

    test('bağlantıdaki code parametresini alır', () {
      expect(
        extractQrCode('https://turboluweb.wasmer.app/qr?code=xyz789'),
        'xyz789',
      );
    });

    test('bağlantının son parçasını kod sayar', () {
      expect(
        extractQrCode('https://turboluweb.wasmer.app/bagla/xyz789'),
        'xyz789',
      );
    });

    test('JSON içindeki code alanını alır', () {
      expect(extractQrCode('{"code":"qwe456"}'), 'qwe456');
    });

    test('boş girdide boş döner', () {
      expect(extractQrCode('   '), '');
    });
  });
}
