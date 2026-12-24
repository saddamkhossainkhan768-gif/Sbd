import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// ছবি/ভয়েসের ফাইল ক্যাশ (v1.20.0): একবার ডাউনলোড হলে ফাইলটা
/// অ্যাপের ক্যাশ ফোল্ডারে থাকে; দ্বিতীয়বার সার্ভার থেকে না এনে
/// লোকাল ফাইল থেকেই দেখানো/বাজানো হয়। ফোনের জায়গা কমলে
/// সিস্টেম নিজে ক্যাশ মুছতে পারে — তখন আবার ডাউনলোড হবে।
class MediaCache {
  MediaCache._();

  /// একই ফাইলের জন্য একসঙ্গে একটাই ডাউনলোড চলবে।
  static final _inFlight = <String, Future<File>>{};

  static String _fileName(String bucket, String path) {
    final hash = sha256.convert('$bucket/$path'.codeUnits).toString();
    final dot = path.lastIndexOf('.');
    final ext = dot >= 0 && path.length - dot <= 6
        ? path.substring(dot)
        : '';
    return '$hash$ext';
  }

  /// ক্যাশে থাকলে লোকাল ফাইল, না থাকলে ডাউনলোড করে ক্যাশে রেখে ফেরত।
  /// [decrypt] দিলে (v1.21.0 এনক্রিপ্টেড media) ডাউনলোড করা
  /// ciphertext খুলে decrypt করা ফাইলটাই ক্যাশে থাকে — ক্যাশ
  /// অ্যাপের নিজের ফোল্ডারে, অন্য অ্যাপ পড়তে পারে না; এতে
  /// দ্বিতীয়বার চাবি ছাড়াই সঙ্গে সঙ্গে বাজে/দেখায়।
  static Future<File> fileFor(
    String bucket,
    String path, {
    Future<List<int>?> Function(List<int> bytes)? decrypt,
  }) {
    final key = '$bucket/$path';
    final existing = _inFlight[key];
    if (existing != null) return existing;
    final future = _fetch(bucket, path, decrypt: decrypt);
    _inFlight[key] = future;
    future.then(
      (_) {
        _inFlight.remove(key);
      },
      onError: (_) {
        _inFlight.remove(key);
      },
    );
    return future;
  }

  /// নিজের পাঠানো ফাইল সরাসরি ক্যাশে রাখা হয়, যাতে নিজের
  /// ছবি/ভয়েস আবার ডাউনলোড করতে না হয়।
  static Future<void> store(String bucket, String path, List<int> bytes) async {
    try {
      final dir = await getApplicationCacheDirectory();
      final cacheDir = Directory('${dir.path}/media/$bucket');
      await cacheDir.create(recursive: true);
      final file = File('${cacheDir.path}/${_fileName(bucket, path)}');
      if (!await file.exists()) await file.writeAsBytes(bytes, flush: true);
    } catch (_) {
      // ক্যাশে রাখা না গেলে পরে ডাউনলোড হবে, সমস্যা নয়।
    }
  }

  static Future<File> _fetch(
    String bucket,
    String path, {
    Future<List<int>?> Function(List<int> bytes)? decrypt,
  }) async {
    final dir = await getApplicationCacheDirectory();
    final cacheDir = Directory('${dir.path}/media/$bucket');
    final file = File('${cacheDir.path}/${_fileName(bucket, path)}');
    if (await file.exists() && await file.length() > 0) return file;
    List<int> bytes = await Supabase.instance.client.storage
        .from(bucket)
        .download(path);
    if (decrypt != null) {
      final clear = await decrypt(bytes);
      if (clear == null) {
        throw StateError('media decrypt failed');
      }
      bytes = clear;
    }
    await cacheDir.create(recursive: true);
    // আগে অস্থায়ী নামে লিখে তারপর বদলানো হয়, যাতে মাঝপথে
    // বন্ধ হলে আধা-লেখা ফাইল ক্যাশে থেকে না যায়।
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path);
    return file;
  }
}
