import 'package:openzclick_core/src/protocol/controller_crypto.dart';
import 'package:openzclick_core/src/protocol/controller_protocol.dart';
import 'package:pointycastle/export.dart';
import 'package:test/test.dart';

void main() {
  group('ControllerCrypto', () {
    late ControllerKeyPair host;
    late ControllerKeyPair device;
    late ControllerCrypto hostSide;
    late ControllerCrypto deviceSide;

    setUp(() {
      host = ControllerCrypto.generateKeyPair();
      device = ControllerCrypto.generateKeyPair();
      // The host derives from the device public key, the device derives from
      // the host public key. Both must land on the same session keys.
      hostSide = ControllerCrypto.derive(
        devicePublicKeyBytes: device.publicKeyBytes,
        localKeyPair: host,
      );
      // The device keeps the same salt order as the host: device key first.
      deviceSide = ControllerCrypto.derive(
        devicePublicKeyBytes: host.publicKeyBytes,
        localKeyPair: device,
        salt: <int>[...device.publicKeyBytes, ...host.publicKeyBytes],
      );
    });

    test('public keys are 64 bytes', () {
      expect(host.publicKeyBytes.length, 64);
      expect(device.publicKeyBytes.length, 64);
    });

    test('both sides derive the same key and iv', () {
      expect(hostSide.aesKey, deviceSide.aesKey);
      expect(hostSide.iv, deviceSide.iv);
      expect(hostSide.aesKey.length, 32);
      expect(hostSide.iv.length, 4);
    });

    test('a frame encrypted by the device decrypts on the host', () {
      final List<int> message = <int>[ControllerMessageType.click, 0x08, 0x00];
      final List<int> frame = deviceSide.encryptFrame(message, counter: 7);
      expect(hostSide.decryptFrame(frame), message);
    });

    test('the counter changes the ciphertext', () {
      final List<int> message = <int>[ControllerMessageType.click, 0x08, 0x00];
      final List<int> first = deviceSide.encryptFrame(message, counter: 1);
      final List<int> second = deviceSide.encryptFrame(message, counter: 2);
      expect(first.sublist(4), isNot(second.sublist(4)));
    });

    test('a tampered frame is rejected', () {
      final List<int> message = <int>[ControllerMessageType.click, 0x08, 0x00];
      final List<int> frame = deviceSide.encryptFrame(message, counter: 3);
      final List<int> tampered = List<int>.of(frame);
      tampered[tampered.length - 1] ^= 0xFF;
      expect(hostSide.decryptFrame(tampered), isNull);
    });

    test('a truncated frame is rejected', () {
      expect(hostSide.decryptFrame(<int>[0, 0, 0, 1]), isNull);
    });

    test('a device key of the wrong length is rejected', () {
      expect(
        () => ControllerCrypto.derive(
          devicePublicKeyBytes: <int>[1, 2, 3],
          localKeyPair: host,
        ),
        throwsArgumentError,
      );
    });
  });

  // The round trips above pass whenever both sides make the same mistake.
  // These vectors come from an independent implementation (Python
  // `cryptography`: ECDH P-256, HKDF-SHA256 with empty info, AES-CCM with a
  // 4-byte tag), so they pin the derivation a real controller performs.
  group('ControllerCrypto against reference vectors', () {
    List<int> hex(String s) => <int>[
          for (int i = 0; i < s.length; i += 2)
            int.parse(s.substring(i, i + 2), radix: 16),
        ];

    final ECDomainParameters curve = ECDomainParameters('secp256r1');
    final BigInt appScalar = BigInt.parse('1d5f3a9c' * 8, radix: 16);
    final ControllerKeyPair app = ControllerKeyPair(
      ECPrivateKey(appScalar, curve),
      ControllerCrypto.encodePoint((curve.G * appScalar)!),
    );
    final List<int> devicePublic = hex(
      '959eedd5454f640b9ab3814da46917111338bccdd34e87aec6d3c3c7dd40b246'
      '289e4af88d711e0d6d60fbef45ffa126ae20e83d9e7a9f25f60d76161ccfee97',
    );

    test('key and iv match the reference derivation', () {
      final ControllerCrypto session = ControllerCrypto.derive(
        devicePublicKeyBytes: devicePublic,
        localKeyPair: app,
      );
      expect(
        session.aesKey,
        hex('c4449a46b94255c59a4af6e0b0a196afe7bf881790dc6af041871ba0c7902ee5'),
      );
      expect(session.iv, hex('e40ed390'));
    });

    test('a frame sealed by the reference decrypts', () {
      final ControllerCrypto session = ControllerCrypto.derive(
        devicePublicKeyBytes: devicePublic,
        localKeyPair: app,
      );
      expect(
        session.decryptFrame(hex('2a00000020c1b3ac6757c4da25')),
        <int>[0x37, 0x08, 0x00, 0x10, 0x01],
      );
    });
  });
}
