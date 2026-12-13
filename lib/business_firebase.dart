import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'business_device_sign_in.dart';
import 'core/diagnostics/app_diagnostics.dart';

class BusinessFirebase {
  BusinessFirebase(this.auth, this.firestore, this.functions, this.diagnostics);

  final FirebaseAuth auth;
  final FirebaseFirestore firestore;
  final FirebaseFunctions functions;
  final AppDiagnostics diagnostics;
  late final _deviceSignIn = BusinessDeviceSignIn(
    projectId: auth.app.options.projectId,
    authenticate: authenticate,
  );
  String? _deviceMobile;

  String? get deviceMobile =>
      isBusinessDeviceEmail(auth.currentUser?.email) ? _deviceMobile : null;

  Future<void> authenticate(
    String email,
    String password, {
    required bool register,
  }) async {
    if (register) {
      await auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
    } else {
      await auth.signInWithEmailAndPassword(email: email, password: password);
    }
  }

  Future<void> authenticateMobile(String mobile) async {
    _deviceMobile = '+91$mobile';
    await _deviceSignIn.signIn(mobile);
  }
}
