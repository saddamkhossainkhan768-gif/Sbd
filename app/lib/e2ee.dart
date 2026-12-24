import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// এন্ড-টু-এন্ড এনক্রিপশন:
/// প্রতিটি ফোনে X25519 keypair থাকে; private key শুধু ফোনের
/// secure storage-এ, public key সার্ভারের device_keys টেবিলে।
/// v1.18.0: ১:১ টেক্সট shared secret (ECDH+HKDF) দিয়ে সরাসরি।
/// v1.21.0: গ্রুপ/ছবি/ভয়েসসহ সব মেসেজে প্রতি মেসেজে random
/// content key; লেখা ও media ওই key দিয়ে AES-256-GCM encrypt,
/// content key প্রতিটি প্রাপকের public key দিয়ে wrap করে
/// message_keys টেবিলে। সার্ভার শুধু ciphertext দেখে।
class E2eeService {
  E2eeService._();
  static final E2eeService instance = E2eeService._();

  static final _x25519 = X25519();
  static final _aesGcm = AesGcm.with256bits();
  static final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  final _storage = const FlutterSecureStorage();
  SimpleKeyPair? _keyPair;
  String? _userId;

  /// peer user id -> (public key, derived AES key)
  final _sharedCache = <String, (String, SecretKey)>{};
  final _peerKeyCache = <String, String?>{};

  /// লগইনের পর ডাকা হয়: keypair না থাকলে বানায়, public key
  /// সার্ভারে তোলে। ব্যর্থ হলেও অ্যাপ চলবে (মেসেজ plaintext যাবে)।
  Future<void> ensureKeyPair(String userId) async {
    try {
      if (_userId == userId && _keyPair != null) return;
      _userId = userId;
      _sharedCache.clear();
      _peerKeyCache.clear();
      final storageKey = 'e2ee_private_$userId';
      final saved = await _storage.read(key: storageKey);
      if (saved != null && saved.isNotEmpty) {
        _keyPair = await _x25519.newKeyPairFromSeed(base64Decode(saved));
      } else {
        _keyPair = await _x25519.newKeyPair();
        final seed = await _keyPair!.extractPrivateKeyBytes();
        await _storage.write(key: storageKey, value: base64Encode(seed));
      }
      final publicKey = await _keyPair!.extractPublicKey();
      await Supabase.instance.client.from('device_keys').upsert({
        'user_id': userId,
        'public_key': base64Encode(publicKey.bytes),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (_) {
      // চাবি না হলেও চ্যাট চলবে; পরের লগইনে আবার চেষ্টা হবে।
    }
  }

  bool get hasKeyPair => _keyPair != null;

  /// অন্য জনের public key (base64), না থাকলে null।
  Future<String?> peerPublicKey(String peerId, {bool refresh = false}) async {
    if (!refresh && _peerKeyCache.containsKey(peerId)) {
      return _peerKeyCache[peerId];
    }
    try {
      final row = await Supabase.instance.client
          .from('device_keys')
          .select('public_key')
          .eq('user_id', peerId)
          .maybeSingle();
      final key = row?['public_key'] as String?;
      _peerKeyCache[peerId] = key;
      return key;
    } catch (_) {
      return null;
    }
  }

  /// আগে দেখা peer key-এর সঙ্গে মিলিয়ে দেখে: 'none' (আগে দেখা হয়নি
  /// বা peer-এর চাবি নেই), 'same', 'changed' (সতর্কবার্তা দরকার)।
  Future<String> checkPeerKey(String peerId, String? currentKey) async {
    if (currentKey == null) return 'none';
    final seen = await _storage.read(key: 'e2ee_seen_$peerId');
    if (seen == null) {
      await _storage.write(key: 'e2ee_seen_$peerId', value: currentKey);
      return 'none';
    }
    return seen == currentKey ? 'same' : 'changed';
  }

  /// সতর্কবার্তা মেনে নিলে নতুন চাবি মনে রাখা হয়।
  Future<void> acceptPeerKey(String peerId, String currentKey) async {
    await _storage.write(key: 'e2ee_seen_$peerId', value: currentKey);
    _sharedCache.remove(peerId);
  }

  Future<SecretKey?> _sharedKey(String peerId, String peerPublicKeyB64) async {
    final cached = _sharedCache[peerId];
    if (cached != null && cached.$1 == peerPublicKeyB64) return cached.$2;
    final keyPair = _keyPair;
    if (keyPair == null) return null;
    final shared = await _x25519.sharedSecretKey(
      keyPair: keyPair,
      remotePublicKey: SimplePublicKey(
        base64Decode(peerPublicKeyB64),
        type: KeyPairType.x25519,
      ),
    );
    final derived = await _hkdf.deriveKey(
      secretKey: shared,
      nonce: utf8.encode('sbd-e2ee-v1'),
      info: utf8.encode('sbd-e2ee-v1'),
    );
    _sharedCache[peerId] = (peerPublicKeyB64, derived);
    return derived;
  }

  /// plaintext -> (encrypted_body, nonce) base64 জোড়া; ব্যর্থ হলে null।
  Future<(String, String)?> encryptFor(String peerId, String plaintext) async {
    try {
      final peerKey = await peerPublicKey(peerId);
      if (peerKey == null) return null;
      final key = await _sharedKey(peerId, peerKey);
      if (key == null) return null;
      return await encryptText(key, plaintext);
    } catch (_) {
      return null;
    }
  }

  /// ciphertext -> plaintext; ব্যর্থ হলে (ভুল চাবি/বদলানো তথ্য) null।
  Future<String?> decryptFrom(
    String peerId,
    String encryptedBody,
    String nonce,
  ) async {
    try {
      final peerKey = await peerPublicKey(peerId);
      if (peerKey == null) return null;
      final key = await _sharedKey(peerId, peerKey);
      if (key == null) return null;
      return await decryptText(key, encryptedBody, nonce);
    } catch (_) {
      return null;
    }
  }

  // ---- v1.21.0: content-key নকশা (গ্রুপ/ছবি/ভয়েস) ----

  final _contentKeyCache = <String, SecretKey>{};

  /// সব প্রাপকের (প্রেরকসহ) public key থাকলে content key বানিয়ে
  /// প্রত্যেকের জন্য wrap করা সারি ফেরত দেয়; কারো চাবি না থাকলে
  /// null (তখন মেসেজ plaintext যাবে, banner দেখাবে)।
  Future<PreparedEncryption?> prepareForRecipients(
    List<String> recipientIds,
  ) async {
    try {
      if (_keyPair == null || recipientIds.isEmpty) return null;
      final rows = await Supabase.instance.client
          .from('device_keys')
          .select('user_id, public_key')
          .inFilter('user_id', recipientIds);
      final keys = {
        for (final row in rows)
          row['user_id'] as String: row['public_key'] as String,
      };
      if (recipientIds.any((id) => !keys.containsKey(id))) return null;
      for (final entry in keys.entries) {
        _peerKeyCache[entry.key] = entry.value;
      }
      final contentKey = SecretKeyData.random(length: 32);
      final contentKeyBytes = await contentKey.extractBytes();
      final wrappedRows = <Map<String, dynamic>>[];
      for (final recipientId in recipientIds) {
        final shared = await _sharedKey(recipientId, keys[recipientId]!);
        if (shared == null) return null;
        final (wrapped, nonce) = await encryptBytes(shared, contentKeyBytes);
        wrappedRows.add({
          'recipient_id': recipientId,
          'wrapped_key': wrapped,
          'nonce': nonce,
        });
      }
      return PreparedEncryption(contentKey, wrappedRows);
    } catch (_) {
      return null;
    }
  }

  /// কোন প্রাপকদের চাবি আছে কিনা (banner-এর জন্য)।
  Future<bool> allHaveKeys(List<String> userIds) async {
    try {
      if (_keyPair == null || userIds.isEmpty) return false;
      final rows = await Supabase.instance.client
          .from('device_keys')
          .select('user_id')
          .inFilter('user_id', userIds);
      final have = {for (final row in rows) row['user_id'] as String};
      return userIds.every(have.contains);
    } catch (_) {
      return false;
    }
  }

  /// মেসেজের content key খোলা: message_keys-এ নিজের সারি থেকে
  /// unwrap। সারি এখনো না এলে (প্রেরক insert করছে) null — পরে
  /// আবার চেষ্টা করা যায়, তাই ব্যর্থতা ক্যাশ করা হয় না।
  Future<SecretKey?> contentKeyFor(String messageId, String senderId) async {
    final cached = _contentKeyCache[messageId];
    if (cached != null) return cached;
    try {
      final row = await Supabase.instance.client
          .from('message_keys')
          .select('wrapped_key, nonce')
          .eq('message_id', messageId)
          .maybeSingle();
      if (row == null) return null;
      final senderKey = await peerPublicKey(senderId);
      if (senderKey == null) return null;
      final shared = await _sharedKey(senderId, senderKey);
      if (shared == null) return null;
      final bytes = await decryptBytes(
        shared,
        row['wrapped_key'] as String,
        row['nonce'] as String,
      );
      if (bytes == null) return null;
      final key = SecretKey(bytes);
      _contentKeyCache[messageId] = key;
      return key;
    } catch (_) {
      return null;
    }
  }

  /// নিজের পাঠানো মেসেজের content key ক্যাশে রাখা, যাতে সঙ্গে
  /// সঙ্গে নিজের ছবি/ভয়েস খোলে।
  void cacheContentKey(String messageId, SecretKey key) {
    _contentKeyCache[messageId] = key;
  }

  // ---- খাঁটি ক্রিপ্টো অংশ (টেস্টের জন্য আলাদা) ----

  static Future<SecretKey> newContentKey() async =>
      SecretKeyData.random(length: 32);

  static Future<(String, String)> encryptBytes(
    SecretKey key,
    List<int> bytes,
  ) async {
    final box = await _aesGcm.encrypt(bytes, secretKey: key);
    final combined = [...box.cipherText, ...box.mac.bytes];
    return (base64Encode(combined), base64Encode(box.nonce));
  }

  static Future<List<int>?> decryptBytes(
    SecretKey key,
    String encrypted,
    String nonce,
  ) async {
    try {
      return await decryptRawBytes(key, base64Decode(encrypted), nonce);
    } catch (_) {
      return null;
    }
  }

  /// media ফাইলের ciphertext (ciphertext+MAC একসঙ্গে) খোলা।
  static Future<List<int>?> decryptRawBytes(
    SecretKey key,
    List<int> combined,
    String nonce,
  ) async {
    try {
      if (combined.length < 16) return null;
      final box = SecretBox(
        combined.sublist(0, combined.length - 16),
        nonce: base64Decode(nonce),
        mac: Mac(combined.sublist(combined.length - 16)),
      );
      return await _aesGcm.decrypt(box, secretKey: key);
    } catch (_) {
      return null;
    }
  }

  static Future<SecretKey> deriveSharedKey(
    SimpleKeyPair keyPair,
    SimplePublicKey remotePublicKey,
  ) async {
    final shared = await _x25519.sharedSecretKey(
      keyPair: keyPair,
      remotePublicKey: remotePublicKey,
    );
    return _hkdf.deriveKey(
      secretKey: shared,
      nonce: utf8.encode('sbd-e2ee-v1'),
      info: utf8.encode('sbd-e2ee-v1'),
    );
  }

  static Future<(String, String)> encryptText(
    SecretKey key,
    String plaintext,
  ) async {
    final box = await _aesGcm.encrypt(utf8.encode(plaintext), secretKey: key);
    // ciphertext-এর শেষে ১৬ বাইট MAC জুড়ে দেওয়া হয়।
    final combined = [...box.cipherText, ...box.mac.bytes];
    return (base64Encode(combined), base64Encode(box.nonce));
  }

  static Future<String?> decryptText(
    SecretKey key,
    String encryptedBody,
    String nonce,
  ) async {
    try {
      final combined = base64Decode(encryptedBody);
      if (combined.length < 16) return null;
      final box = SecretBox(
        combined.sublist(0, combined.length - 16),
        nonce: base64Decode(nonce),
        mac: Mac(combined.sublist(combined.length - 16)),
      );
      final clear = await _aesGcm.decrypt(box, secretKey: key);
      return utf8.decode(clear);
    } catch (_) {
      return null;
    }
  }
}

/// পাঠানোর জন্য তৈরি content key ও message_keys-এর সারি।
class PreparedEncryption {
  PreparedEncryption(this.contentKey, this.wrappedRows);
  final SecretKey contentKey;
  final List<Map<String, dynamic>> wrappedRows;
}
