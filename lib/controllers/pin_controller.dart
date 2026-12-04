import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mengelola PIN dengan PBKDF2-HMAC-SHA-256 bersalt; PIN asli tidak disimpan.
class PinController {
  PinController._();

  /// Satu pengelola PIN bersama untuk seluruh aplikasi.
  static final PinController instance = PinController._();

  /// Kunci penyimpanan untuk nilai acak yang dipakai saat membuat hash PIN.
  static const _saltKey = 'private_pin_salt';

  /// Kunci penyimpanan untuk hash PIN; PIN asli tidak disimpan.
  static const _hashKey = 'private_pin_hash';

  /// Jumlah putaran derivasi agar percobaan menebak hash PIN lebih lambat.
  static const _iterations = 100000;

  /// Memeriksa apakah salt dan hash PIN sudah tersimpan di perangkat.
  Future<bool> get hasPin async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey(_saltKey) && prefs.containsKey(_hashKey);
  }

  /// Memvalidasi PIN sepanjang 1–10 angka, lalu membandingkan hash masukan dengan
  /// hash yang tersimpan. Mengembalikan `false` jika PIN belum dibuat.
  Future<bool> verify(String pin) async {
    if (!RegExp(r'^\d{1,10}$').hasMatch(pin)) return false;
    final prefs = await SharedPreferences.getInstance();
    final salt = prefs.getString(_saltKey);
    final expected = prefs.getString(_hashKey);
    if (salt == null || expected == null) return false;
    return _hash(salt, pin) == expected;
  }

  /// Membuat salt acak dan menyimpan hash dari PIN sepanjang 1–10 angka.
  /// PIN dalam bentuk aslinya tidak pernah ditulis ke penyimpanan.
  Future<void> setPin(String pin) async {
    if (!RegExp(r'^\d{1,10}$').hasMatch(pin)) {
      throw ArgumentError('PIN harus terdiri dari 1–10 angka.');
    }
    final random = Random.secure();
    final salt = base64Url.encode(
      List<int>.generate(16, (_) => random.nextInt(256)),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_saltKey, salt);
    await prefs.setString(_hashKey, _hash(salt, pin));
  }

  /// Menghasilkan hash PBKDF2-HMAC-SHA-256 menggunakan salt unik.
  /// Hasilnya dipakai saat menyimpan maupun memverifikasi PIN.
  String _hash(String salt, String pin) {
    final hmac = Hmac(sha256, utf8.encode(pin));
    final saltBytes = utf8.encode(salt);
    var block = hmac.convert([...saltBytes, 0, 0, 0, 1]).bytes;
    final derived = Uint8List.fromList(block);
    // Gabungkan hasil HMAC berulang kali agar tebakan PIN memerlukan lebih
    // banyak komputasi dibandingkan hash satu putaran.
    for (var round = 1; round < _iterations; round++) {
      block = hmac.convert(block).bytes;
      for (var index = 0; index < derived.length; index++) {
        derived[index] ^= block[index];
      }
    }
    return derived.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }
}
