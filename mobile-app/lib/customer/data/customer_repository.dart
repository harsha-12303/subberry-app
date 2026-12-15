import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/diagnostics/app_diagnostics.dart';
import '../../core/firebase/firestore_paths.dart';
import '../models/account_profile.dart';

class CustomerRepository {
  const CustomerRepository(this._firestore, this._diagnostics);

  final FirebaseFirestore _firestore;
  final AppDiagnostics _diagnostics;

  DocumentReference<Map<String, dynamic>> _profile(String uid) =>
      _firestore.collection(FirestorePaths.portalProfiles).doc(uid);

  Future<AccountProfile?> readProfile(String uid) =>
      _trace('readProfile', () async {
        final data = (await _profile(
          uid,
        ).get(const GetOptions(source: Source.server))).data();
        return data == null ? null : AccountProfile.fromData(data);
      });

  Future<AccountProfile> createCustomerProfile({
    required String uid,
    required String name,
    required String email,
  }) => _trace('createProfile', () {
    final reference = _profile(uid);
    return _firestore.runTransaction((transaction) async {
      final data = (await transaction.get(reference)).data();
      if (data != null) return AccountProfile.fromData(data);

      transaction.set(reference, {
        'role': AccountRole.customer.name,
        'name': name,
        if (email.isNotEmpty) 'email': email,
        'createdAt': FieldValue.serverTimestamp(),
      });
      return AccountProfile(
        role: AccountRole.customer,
        name: name,
        email: email,
      );
    });
  });

  Future<void> updateProfile(String uid, AccountProfile profile) => _trace(
    'updateProfile',
    () => _profile(uid).update({
      'name': profile.name,
      'email': profile.email,
      'mobile': profile.mobile,
      'location': profile.location,
    }),
  );

  Future<T> _trace<T>(String operation, Future<T> Function() action) =>
      _diagnostics.trace(
        feature: 'customer',
        layer: 'firestore',
        operation: operation,
        action: (_) => action(),
      );
}
