import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../accounts.dart';
import '../../core/diagnostics/app_diagnostics.dart';
import '../../core/firebase/firestore_paths.dart';
import '../models/customer_business.dart';
import '../models/customer_membership.dart';

const _membershipCheckoutVersion = 2;

typedef CustomerMembershipSnapshot = ({
  List<CustomerMembership> records,
  bool fromCache,
});

abstract interface class CustomerExperienceRepository {
  bool get testMode;
  Future<CustomerCatalogPage> loadCatalog({String? cursor});
  Stream<CustomerMembershipSnapshot> watchMemberships(String uid);
  Stream<List<CustomerBillPayment>> watchBillPayments(String uid);
  Stream<List<CustomerNotice>> watchNotifications(String uid);
  Future<CustomerMembership> getMembership(String uid, String id);
  Future<MembershipActivation> activate(String businessId, String planId);
  Future<MembershipCheckout> prepareCheckout(String businessId, String planId);
  Future<MembershipCheckout> prepareBillCheckout(
    String membershipId,
    int amountPaise,
    String attemptId,
  );
  Future<void> abandonBillCheckout(String membershipId, String attemptId);
  Future<MembershipCheckout> verifyCheckout(
    String checkoutId, {
    MembershipPaymentCallback? callback,
    MembershipUpiContact? upi,
    String? outcome,
    bool starting = false,
  });
  Future<CustomerBillQuote> quoteBill(String membershipId, int amountPaise);
  Future<Uri> prepareDirectBillPayment(
    String membershipId,
    CustomerBillQuote quote,
  );
  Future<void> markRead(String uid, String id);
}

abstract interface class CustomerCatalogCache {
  Future<List<CustomerBusiness>> readCachedCatalog();
}

class FirebaseCustomerExperienceRepository
    implements CustomerExperienceRepository, CustomerCatalogCache {
  const FirebaseCustomerExperienceRepository(
    this._firestore,
    this._functions,
    this._diagnostics, {
    required this.testMode,
    this.catalogCacheKey,
    this.storageEmulator,
  });

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;
  final AppDiagnostics _diagnostics;
  final String? catalogCacheKey;
  static const _catalogStorage = FlutterSecureStorage();
  final Uri? storageEmulator;
  @override
  final bool testMode;

  @override
  Future<CustomerCatalogPage> loadCatalog({String? cursor}) async {
    final data = await _call('listCustomerCatalog', {'cursor': ?cursor});
    final businesses = data['businesses'] as List;
    final key = catalogCacheKey;
    if (cursor == null && key != null) {
      unawaited(_saveCatalog(key, businesses));
    }
    return (
      businesses: _catalogBusinesses(businesses),
      cursor: data['cursor'] as String?,
    );
  }

  List<CustomerBusiness> _catalogBusinesses(List businesses) => businesses
      .map((business) {
        final fields = objectMap(business);
        fields['logo'] = _imageUrl(fields['logo']);
        fields['cover'] = _imageUrl(fields['cover']);
        return CustomerBusiness.fromMap(fields);
      })
      .toList(growable: false);

  @override
  Future<List<CustomerBusiness>> readCachedCatalog() async {
    final key = catalogCacheKey;
    if (key == null) return const [];
    try {
      final stored = await _catalogStorage.read(key: key);
      if (stored == null) return const [];
      final cache = objectMap(jsonDecode(stored));
      final savedAt = DateTime.fromMillisecondsSinceEpoch(
        cache['savedAt'] as int,
      );
      if (DateTime.now().difference(savedAt) > const Duration(days: 1)) {
        return const [];
      }
      return _catalogBusinesses(cache['businesses'] as List);
    } on Exception {
      return const [];
    } on TypeError {
      return const [];
    }
  }

  Future<void> _saveCatalog(String key, List businesses) async {
    try {
      await _catalogStorage.write(
        key: key,
        value: jsonEncode({
          'savedAt': DateTime.now().millisecondsSinceEpoch,
          'businesses': businesses,
        }),
      );
    } on Exception {
      // The network response remains usable when local storage is unavailable.
    }
  }

  CollectionReference<Map<String, dynamic>> get _memberships =>
      _firestore.collection(FirestorePaths.customerMemberships);

  @override
  Stream<CustomerMembershipSnapshot> watchMemberships(String uid) =>
      _memberships
          .where('customerId', isEqualTo: uid)
          .snapshots(includeMetadataChanges: true)
          .map(
            (snapshot) => (
              records: snapshot.docs
                  .map((doc) => _membership(doc.id, doc.data()))
                  .toList(growable: false),
              fromCache: snapshot.metadata.isFromCache,
            ),
          )
          .handleError(_streamError('watchMemberships'));

  @override
  Future<CustomerMembership> getMembership(String uid, String id) async {
    final snapshot = await _memberships
        .doc(id)
        .get(const GetOptions(source: Source.server));
    final data = snapshot.data();
    if (data == null || data['customerId'] != uid) {
      throw const AccountException('Membership not found.');
    }
    return _membership(snapshot.id, data);
  }

  CustomerMembership _membership(String id, Map<String, dynamic> data) =>
      CustomerMembership.fromMap(id, {
        ...data,
        'businessLogo': _imageUrl(data['businessLogo']),
      });

  @override
  Stream<List<CustomerBillPayment>> watchBillPayments(String uid) => _firestore
      .collection(FirestorePaths.transactions)
      .where('source', isEqualTo: 'subberry_bill_checkout')
      .where('customerId', isEqualTo: uid)
      .snapshots()
      .map(
        (snapshot) => [
          for (final record in snapshot.docs)
            CustomerBillPayment.fromMap(record.data()),
        ],
      )
      .handleError(_streamError('watchBillPayments'));

  String _imageUrl(Object? value) {
    final url = textValue(value);
    final emulator = storageEmulator;
    if (emulator == null) return url;
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'firebasestorage.googleapis.com' ||
        !uri.path.startsWith('/v0/b/demo-')) {
      return url;
    }
    return uri
        .replace(
          scheme: emulator.scheme,
          host: emulator.host,
          port: emulator.port,
        )
        .toString();
  }

  CollectionReference<Map<String, dynamic>> _notifications(String uid) =>
      _firestore
          .collection(FirestorePaths.portalProfiles)
          .doc(uid)
          .collection(FirestorePaths.notifications);

  @override
  Stream<List<CustomerNotice>> watchNotifications(String uid) =>
      _notifications(uid)
          .orderBy('visibleAt')
          .snapshots()
          .map(
            (snapshot) => snapshot.docs
                .map((doc) => CustomerNotice.fromMap(doc.id, doc.data()))
                .toList(growable: false),
          )
          .handleError(_streamError('watchNotifications'));

  void Function(Object, StackTrace) _streamError(String operation) =>
      (error, stack) {
        _diagnostics.failure('customer', 'firestore', operation, error, stack);
        Error.throwWithStackTrace(error, stack);
      };

  @override
  Future<void> markRead(String uid, String id) => _diagnostics.trace(
    feature: 'customer',
    layer: 'firestore',
    operation: 'markNotificationRead',
    action: (_) => _notifications(uid).doc(id).update({'read': true}),
  );

  @override
  Future<MembershipActivation> activate(
    String businessId,
    String planId,
  ) async {
    final data = await _call('activateCustomerTestMembership', {
      'businessId': businessId,
      'planId': planId,
    });
    return (
      membershipId: data['membershipId'] as String,
      alreadyActive: data['alreadyActive'] == true,
    );
  }

  @override
  Future<MembershipCheckout> prepareCheckout(
    String businessId,
    String planId,
  ) async => MembershipCheckout.fromMap(
    await _call('prepareCustomerMembershipCheckout', {
      'businessId': businessId,
      'planId': planId,
      'checkoutVersion': _membershipCheckoutVersion,
    }),
  );

  @override
  Future<MembershipCheckout> verifyCheckout(
    String checkoutId, {
    MembershipPaymentCallback? callback,
    MembershipUpiContact? upi,
    String? outcome,
    bool starting = false,
  }) async => MembershipCheckout.fromMap(
    await _call('verifyCustomerMembershipCheckout', {
      'checkoutId': checkoutId,
      'checkoutVersion': _membershipCheckoutVersion,
      'orderId': ?callback?.orderId,
      'paymentId': ?callback?.paymentId,
      'signature': ?callback?.signature,
      'outcome': ?outcome,
      if (upi != null) 'upi': {'email': upi.email, 'contact': upi.contact},
      if (starting) 'starting': true,
    }),
  );

  @override
  Future<MembershipCheckout> prepareBillCheckout(
    String membershipId,
    int amountPaise,
    String attemptId,
  ) async => MembershipCheckout.fromMap(
    await _call('prepareCustomerBillCheckout', {
      'membershipId': membershipId,
      'amountPaise': amountPaise,
      'attemptId': attemptId,
      'checkoutVersion': _membershipCheckoutVersion,
    }),
  );

  @override
  Future<void> abandonBillCheckout(
    String membershipId,
    String attemptId,
  ) async {
    await _call('abandonCustomerBillCheckout', {
      'membershipId': membershipId,
      'attemptId': attemptId,
    });
  }

  @override
  Future<CustomerBillQuote> quoteBill(
    String membershipId,
    int amountPaise,
  ) async {
    final data = await _call(
      testMode ? 'quoteCustomerTestBill' : 'quoteCustomerBill',
      {'membershipId': membershipId, 'amountPaise': amountPaise},
    );
    return billQuoteFromMap(data);
  }

  @override
  Future<Uri> prepareDirectBillPayment(
    String membershipId,
    CustomerBillQuote quote,
  ) async {
    final data = await _call('prepareDirectCustomerBillPayment', {
      'membershipId': membershipId,
      'amountPaise': quote.amountPaise,
      'expectedPayablePaise': quote.payablePaise,
    });
    final url = Uri.tryParse(data['upiUrl'] as String? ?? '');
    if (url == null ||
        url.scheme != 'upi' ||
        url.authority != 'pay' ||
        url.path.isNotEmpty ||
        url.hasFragment ||
        !RegExp(r'^[a-zA-Z0-9._-]+@[a-zA-Z0-9.-]+$')
            .hasMatch(url.queryParameters['pa'] ?? '') ||
        url.queryParameters['cu'] != 'INR' ||
        url.queryParameters['am'] !=
            (quote.payablePaise / 100).toStringAsFixed(2)) {
      throw const AccountException('Could not open the UPI payment.');
    }
    return url;
  }

  Future<Map<String, dynamic>> _call(
    String name,
    Map<String, Object?> arguments,
  ) async {
    try {
      return await _diagnostics.trace(
        feature: 'customer',
        layer: 'functions_client',
        operation: name,
        action: (traceId) async => objectMap(
          (await _functions.httpsCallable(name).call({
            ...arguments,
            'traceId': traceId,
          })).data,
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      throw AccountException(
        error.message ?? 'Could not complete this request. Try again.',
      );
    }
  }
}
