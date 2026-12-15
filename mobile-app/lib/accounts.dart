import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'customer/data/customer_repository.dart';
import 'customer/models/account_profile.dart';

export 'customer/models/account_profile.dart';

class AccountException implements Exception {
  const AccountException(this.message);

  final String message;

  @override
  String toString() => message;
}

String accountError(Object error) {
  if (error is AccountException) return error.message;
  if (error is FirebaseAuthException) {
    return switch (error.code) {
      'weak-password' => 'Choose a stronger password.',
      'invalid-email' => 'Enter a valid email address.',
      'invalid-phone-number' =>
        'Enter a valid phone number with its country code.',
      'invalid-verification-code' =>
        'Check the verification code and try again.',
      'session-expired' => 'The verification code expired. Request a new code.',
      'email-already-in-use' =>
        'An account already uses this email. Sign in instead.',
      'account-exists-with-different-credential' =>
        'Sign in with the method you originally used for this email.',
      'invalid-credential' ||
      'invalid-login-credentials' ||
      'wrong-password' ||
      'user-not-found' => 'Check your email and password and try again.',
      'user-disabled' => 'This account has been disabled.',
      'too-many-requests' => 'Too many attempts. Please try again later.',
      'operation-not-allowed' => 'This sign-in method is not available yet.',
      'network-request-failed' =>
        'Check your internet connection and try again.',
      _ => 'We couldn’t complete that request. Please try again.',
    };
  }
  if (error is FirebaseException) {
    return switch (error.code) {
      'permission-denied' => 'Your account does not have access to do that.',
      'unavailable' ||
      'deadline-exceeded' => 'Check your connection and try again.',
      _ => 'Could not complete the request. Please try again.',
    };
  }
  return 'We couldn’t access your profile. Please try again.';
}

class AccountSession {
  AccountSession(this._auth, this._customers);

  final FirebaseAuth _auth;
  final CustomerRepository _customers;
  Future<void>? _googleReady;

  Stream<User?> get authChanges => _auth.authStateChanges().map(_customerUser);
  User? get currentUser => _customerUser(_auth.currentUser);

  User? _customerUser(User? user) => user?.isAnonymous == true ? null : user;

  Future<AccountProfile?> readProfile(String uid) =>
      _customers.readProfile(uid);

  Future<(User, AccountProfile?)> authenticate({
    required String email,
    required String password,
    String? name,
  }) async {
    final credential = name == null
        ? await _auth.signInWithEmailAndPassword(
            email: email,
            password: password,
          )
        : await _auth.createUserWithEmailAndPassword(
            email: email,
            password: password,
          );
    return _acceptCustomer(credential, registrationName: name);
  }

  Future<(User, AccountProfile?)?> signInWithGoogle() async {
    final google = GoogleSignIn.instance;
    try {
      await (_googleReady ??= google.initialize());
      final account = await google.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) {
        throw const AccountException('Google did not return a sign-in token.');
      }
      final credential = await _auth.signInWithCredential(
        GoogleAuthProvider.credential(idToken: idToken),
      );
      return await _acceptCustomer(credential);
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      throw const AccountException(
        'Google sign-in could not finish. Please try again.',
      );
    }
  }

  Future<(User, AccountProfile?)?> signInWithApple() async {
    final apple = AppleAuthProvider()
      ..addScope('email')
      ..addScope('name');
    try {
      final credential = await _auth.signInWithProvider(apple);
      return await _acceptCustomer(credential);
    } on FirebaseAuthException catch (error) {
      if (error.code == 'web-context-canceled' || error.code == 'canceled') {
        return null;
      }
      rethrow;
    }
  }

  Future<(User, AccountProfile?)> _acceptCustomer(
    UserCredential credential, {
    String? registrationName,
  }) async {
    final user = credential.user!;
    try {
      final profile =
          await readProfile(user.uid) ??
          await createCustomerProfile(user, name: registrationName);
      _requireCustomer(profile);
      return (user, profile);
    } catch (error) {
      if (currentUser?.uid == user.uid) await signOut();
      if (registrationName != null && error is! AccountException) {
        throw const AccountException(
          'Your sign-in was created. Please sign in again.',
        );
      }
      rethrow;
    }
  }

  void _requireCustomer(AccountProfile? profile) {
    if (profile?.role == AccountRole.business) {
      throw const AccountException(
        'Business accounts sign in with a phone number.',
      );
    }
  }

  Future<AccountProfile> createCustomerProfile(User user, {String? name}) {
    final displayName = (name ?? user.displayName ?? '').trim();
    final email = user.email?.trim() ?? '';
    return _customers.createCustomerProfile(
      uid: user.uid,
      name: String.fromCharCodes(displayName.runes.take(80)),
      email: AccountProfile.validEmail(email) ? email : '',
    );
  }

  Future<void> updateProfile(String uid, AccountProfile profile) =>
      _customers.updateProfile(uid, profile);

  Future<void> resetPassword(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (error) {
      if (error.code != 'user-not-found') rethrow;
    }
  }

  Future<void> signOut() async {
    await _auth.signOut();
    if (_googleReady != null) {
      try {
        await GoogleSignIn.instance.signOut();
      } on GoogleSignInException {
        // The Firebase session has already been closed.
      }
    }
  }
}
