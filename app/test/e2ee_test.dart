import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sbd/e2ee.dart';

void main() {
  test('E2E: দুই পক্ষ একই চাবি পায়, মেসেজ খোলে, অন্য কেউ পারে না', () async {
    final x25519 = X25519();
    final alice = await x25519.newKeyPair();
    final bob = await x25519.newKeyPair();
    final eve = await x25519.newKeyPair();

    final aliceKey = await E2eeService.deriveSharedKey(
      alice,
      await bob.extractPublicKey(),
    );
    final bobKey = await E2eeService.deriveSharedKey(
      bob,
      await alice.extractPublicKey(),
    );
    final eveKey = await E2eeService.deriveSharedKey(
      eve,
      await alice.extractPublicKey(),
    );

    const message = 'আসসালামু আলাইকুম, কেমন আছেন? 🔒';
    final (cipher, nonce) = await E2eeService.encryptText(aliceKey, message);

    // ciphertext-এ আসল লেখা নেই।
    expect(cipher.contains('আসসালামু'), isFalse);
    // প্রাপক খুলতে পারে, প্রেরকও (নিজের মেসেজ) পারে।
    expect(await E2eeService.decryptText(bobKey, cipher, nonce), message);
    expect(await E2eeService.decryptText(aliceKey, cipher, nonce), message);
    // তৃতীয় পক্ষ পারে না।
    expect(await E2eeService.decryptText(eveKey, cipher, nonce), isNull);
    // বদলানো ciphertext ধরা পড়ে (MAC)।
    final tampered = cipher.replaceRange(0, 1, cipher[0] == 'A' ? 'B' : 'A');
    expect(await E2eeService.decryptText(bobKey, tampered, nonce), isNull);
  });

  test('v1.21: গ্রুপ content key wrap/unwrap, media roundtrip, '
      'তৃতীয় পক্ষ পারে না', () async {
    final x25519 = X25519();
    final sender = await x25519.newKeyPair();
    final memberA = await x25519.newKeyPair();
    final memberB = await x25519.newKeyPair();
    final eve = await x25519.newKeyPair();

    // প্রতি মেসেজে random content key; লেখা ও media ওই key দিয়ে।
    final contentKey = await E2eeService.newContentKey();
    final contentKeyBytes = await contentKey.extractBytes();
    const text = 'গ্রুপের গোপন কথা';
    final (cipher, nonce) = await E2eeService.encryptText(contentKey, text);
    final mediaBytes = List<int>.generate(5000, (i) => i % 251);
    final (mediaCipher, mediaNonce) =
        await E2eeService.encryptBytes(contentKey, mediaBytes);

    // প্রতিটি সদস্যের জন্য wrap; সদস্য unwrap করে পড়তে পারে।
    for (final member in [memberA, memberB, sender]) {
      final wrapKey = await E2eeService.deriveSharedKey(
        sender,
        await member.extractPublicKey(),
      );
      final (wrapped, wrapNonce) =
          await E2eeService.encryptBytes(wrapKey, contentKeyBytes);
      final unwrapKey = await E2eeService.deriveSharedKey(
        member,
        await sender.extractPublicKey(),
      );
      final unwrapped =
          await E2eeService.decryptBytes(unwrapKey, wrapped, wrapNonce);
      expect(unwrapped, contentKeyBytes);
      final key = SecretKey(unwrapped!);
      expect(await E2eeService.decryptText(key, cipher, nonce), text);
      expect(
        await E2eeService.decryptBytes(key, mediaCipher, mediaNonce),
        mediaBytes,
      );
    }

    // তৃতীয় পক্ষ wrap খুলতে পারে না, media-ও না।
    final eveWrapKey = await E2eeService.deriveSharedKey(
      eve,
      await sender.extractPublicKey(),
    );
    final senderWrapKey = await E2eeService.deriveSharedKey(
      sender,
      await memberA.extractPublicKey(),
    );
    final (wrapped, wrapNonce) =
        await E2eeService.encryptBytes(senderWrapKey, contentKeyBytes);
    expect(
      await E2eeService.decryptBytes(eveWrapKey, wrapped, wrapNonce),
      isNull,
    );
    final eveContentKey = await E2eeService.newContentKey();
    expect(
      await E2eeService.decryptBytes(eveContentKey, mediaCipher, mediaNonce),
      isNull,
    );
    // বদলানো media ciphertext ধরা পড়ে (MAC)।
    final tampered = mediaCipher.replaceRange(
      0,
      1,
      mediaCipher[0] == 'A' ? 'B' : 'A',
    );
    expect(
      await E2eeService.decryptBytes(contentKey, tampered, mediaNonce),
      isNull,
    );
  });
}
