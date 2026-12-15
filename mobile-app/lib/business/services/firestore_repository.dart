import 'dart:collection';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../../accounts.dart';
import '../../core/diagnostics/app_diagnostics.dart';
import '../../core/firebase/firestore_paths.dart';
import '../models/business_management.dart';

class FirestoreDocument {
  const FirestoreDocument({required this.id, required this.data});

  final String id;
  final Map<String, dynamic> data;
}

class BusinessRecords extends UnmodifiableListView<FirestoreDocument> {
  BusinessRecords(
    super.source, {
    required this.isFromCache,
    required this.lastSynced,
  });

  final bool isFromCache;
  final DateTime? lastSynced;

  BusinessRecords filtered(bool Function(FirestoreDocument) test) =>
      BusinessRecords(
        where(test).toList(growable: false),
        isFromCache: isFromCache,
        lastSynced: lastSynced,
      );

  static List<FirestoreDocument>? totalsSource(
    List<FirestoreDocument>? records,
  ) =>
      records is BusinessRecords &&
          records.isFromCache &&
          records.isEmpty &&
          records.lastSynced == null
      ? null
      : records;
}

class FirestoreRepository {
  const FirestoreRepository(this._database, this._diagnostics, this._functions);

  final FirebaseFirestore _database;
  final AppDiagnostics _diagnostics;
  final FirebaseFunctions _functions;

  DocumentReference<Map<String, dynamic>> _business(String businessId) =>
      _database.collection(FirestorePaths.businesses).doc(businessId);

  Stream<FirestoreDocument?> watchBusinessRecord(String businessId) =>
      _business(businessId)
          .snapshots(includeMetadataChanges: true)
          .where((record) => record.exists || !record.metadata.isFromCache)
          .map((record) {
            final data = record.data();
            return data == null
                ? null
                : FirestoreDocument(id: record.id, data: data);
          });

  Stream<Map<String, dynamic>?> watchWorkspaceStatus(String businessId) =>
      _business(businessId)
          .snapshots(includeMetadataChanges: true)
          .where((snapshot) => !snapshot.metadata.isFromCache)
          .map((snapshot) => snapshot.data());

  Stream<void> watchPendingApplications() => _database
      .collection(FirestorePaths.businesses)
      .where('isBusinessApplication', isEqualTo: true)
      .where('status', isEqualTo: 'pending')
      .orderBy('createdAt', descending: true)
      .limit(50)
      .snapshots(includeMetadataChanges: true)
      .where((snapshot) => !snapshot.metadata.isFromCache)
      .map((_) {});

  Stream<void> watchPendingProfileEdits() => _database
      .collection(FirestorePaths.businesses)
      .where('profileEditStatus', isEqualTo: 'pending')
      .snapshots()
      .where((snapshot) => !snapshot.metadata.isFromCache)
      .map((_) {});

  DocumentReference<Map<String, dynamic>> _paymentVerification(
    String businessId,
  ) =>
      _business(businessId)
          .collection(FirestorePaths.businessVerification)
          .doc(FirestorePaths.paymentVerification);

  Future<Map<String, dynamic>?> getPaymentVerification(String businessId) =>
      _paymentVerification(businessId)
          .get(const GetOptions(source: Source.server))
          .then((snapshot) => snapshot.data());

  Stream<Map<String, dynamic>?> watchPaymentVerification(String businessId) =>
      _paymentVerification(businessId)
          .snapshots(includeMetadataChanges: true)
          .where((snapshot) => !snapshot.metadata.isFromCache)
          .map((snapshot) => snapshot.data());

  CollectionReference<Map<String, dynamic>> _verificationNotices(
    String businessId,
  ) =>
      _business(businessId)
          .collection(FirestorePaths.businessVerificationNotices);

  Stream<List<FirestoreDocument>> watchVerificationNotices(String businessId) =>
      _watch(
        _verificationNotices(businessId)
            .orderBy('createdAt', descending: true)
            .limit(50),
      );

  Future<void> markVerificationNoticeRead(String businessId, String noticeId) =>
      _verificationNotices(businessId).doc(noticeId).update({'read': true});

  Stream<List<FirestoreDocument>> watchBusinessSubscriptions(
    String businessId, {
    String? customerId,
  }) {
    final subscriptions = _database
        .collection(FirestorePaths.subscriptions)
        .where('businessId', isEqualTo: businessId);
    return _watch(
      customerId == null
          ? subscriptions
          : subscriptions.where('customerId', isEqualTo: customerId),
    ).map(
      (records) => records.filtered(
        (record) => BusinessSubscription.isVerifiedRecord(record.data),
      ),
    );
  }

  Stream<List<FirestoreDocument>> watchBusinessTransactions(
    String businessId, {
    String? customerId,
  }) {
    final transactions = _database
        .collection(FirestorePaths.transactions)
        .where('businessId', isEqualTo: businessId);
    return _verified(
      customerId == null
          ? transactions
          : transactions.where('customerId', isEqualTo: customerId),
    ).map(
      (records) => records.filtered(
        (record) => record.data['source'] != 'subberry_membership_checkout',
      ),
    );
  }

  Stream<List<FirestoreDocument>> watchBusinessCustomers(String businessId) =>
      _watch(_business(businessId).collection(FirestorePaths.customers));

  Stream<List<FirestoreDocument>> watchBusinessLoyaltyMembers(
    String businessId,
  ) => _watch(_business(businessId).collection(FirestorePaths.loyaltyMembers));

  Stream<List<FirestoreDocument>> watchBusinessPlans(
    String businessId, {
    bool includePurchaseMemberships = false,
  }) => _watch(_business(businessId).collection(FirestorePaths.plans)).map(
    (records) => includePurchaseMemberships
        ? records
        : records.filtered(
            (record) => record.data['planType'] != purchaseMembershipPlanType,
          ),
  );

  Stream<Map<String, dynamic>?> watchStandardMembershipLevels() => _database
      .collection(FirestorePaths.membershipLevels)
      .doc(FirestorePaths.standardMembershipLevels)
      .snapshots()
      .map((snapshot) => snapshot.data());

  Future<void> createBusinessMembership({
    required String businessId,
    required BusinessMembershipPlan plan,
  }) async {
    try {
      await _diagnostics.trace(
        feature: 'memberships',
        layer: 'functions_client',
        operation: 'createBusinessMembership',
        action: (traceId) =>
            _functions.httpsCallable('createBusinessMembership').call({
              'businessId': businessId,
              'plan': plan.toFirestore(),
              'traceId': traceId,
            }),
      );
    } on FirebaseFunctionsException catch (error) {
      if (error.code == 'already-exists' ||
          error.code == 'failed-precondition' ||
          error.code == 'invalid-argument' ||
          error.code == 'permission-denied' ||
          error.code == 'unauthenticated') {
        throw AccountException(
          error.message ?? 'Could not create the membership.',
        );
      }
      rethrow;
    }
  }

  Future<void> saveBusinessPlan({
    required String businessId,
    required String planId,
    required BusinessMembershipPlan plan,
  }) => _diagnostics.trace(
    feature: 'memberships',
    layer: 'firestore',
    operation: 'saveBusinessPlan',
    action: (_) => _business(businessId)
        .collection(FirestorePaths.plans)
        .doc(planId)
        .update({
          ...plan.toFirestore(),
          'updatedAt': FieldValue.serverTimestamp(),
        }),
  );

  Stream<BusinessRecords> _verified(Query<Map<String, dynamic>> query) =>
      _watch(query).map(
        (records) => records.filtered(
          (record) => record.data['paymentVerificationStatus'] == 'verified',
        ),
      );

  Stream<BusinessRecords> _watch(Query<Map<String, dynamic>> query) {
    DateTime? lastSynced;
    return query.snapshots(includeMetadataChanges: true).map((snapshot) {
      final cached = snapshot.metadata.isFromCache;
      if (!cached) lastSynced = DateTime.now();
      return BusinessRecords(
        [
          for (final record in snapshot.docs)
            FirestoreDocument(id: record.id, data: record.data()),
        ],
        isFromCache: cached,
        lastSynced: lastSynced,
      );
    });
  }
}
