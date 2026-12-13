import 'dart:convert';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const _deviceDomain = '@device.subberry.example';

bool isBusinessDeviceEmail(String? email) =>
    email?.endsWith(_deviceDomain) ?? false;

class BusinessDeviceSignIn {
  BusinessDeviceSignIn({required String projectId, required this.authenticate})
    : _storageKey = 'business-device-accounts.$projectId';

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );

  final Future<void> Function(
    String email,
    String password, {
    required bool register,
  })
  authenticate;
  final String _storageKey;

  Future<void> signIn(String mobile) async {
    if (!RegExp(r'^[6-9]\d{9}$').hasMatch(mobile)) {
      throw const FormatException('Enter a valid Indian mobile number.');
    }
    final saved = await _storage.read(key: _storageKey);
    final accounts = saved == null
        ? <String, dynamic>{}
        : jsonDecode(saved) as Map<String, dynamic>;
    final existing = accounts[mobile] as Map<String, dynamic>?;
    final account =
        existing ??
        {
          'email': 'owner-${_randomToken(18).toLowerCase()}$_deviceDomain',
          'password': 'Sb1!${_randomToken(32)}',
          'created': false,
        };
    final email = account['email'] as String;
    final password = account['password'] as String;
    if (account['created'] == true) {
      await authenticate(email, password, register: false);
      return;
    }

    if (existing == null) {
      // Save the credential before Firebase creates the user so a retry uses the same UID.
      accounts[mobile] = account;
      await _storage.write(key: _storageKey, value: jsonEncode(accounts));
    }
    try {
      await authenticate(email, password, register: true);
    } on FirebaseAuthException catch (error) {
      if (error.code != 'email-already-in-use') rethrow;
      await authenticate(email, password, register: false);
    }
    account['created'] = true;
    await _storage.write(key: _storageKey, value: jsonEncode(accounts));
  }

  String _randomToken(int length) {
    final random = Random.secure();
    return base64UrlEncode(
      List<int>.generate(length, (_) => random.nextInt(256)),
    ).replaceAll('=', '');
  }
}
