import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../core/firebase/firestore_paths.dart';

enum SupportInbox { mine, business, support }

typedef SupportDocument = DocumentSnapshot<Map<String, dynamic>>;
typedef SupportPage = QuerySnapshot<Map<String, dynamic>>;

class SupportRepository {
  const SupportRepository(this._firestore, this._functions);

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;

  CollectionReference<Map<String, dynamic>> get _tickets =>
      _firestore.collection(FirestorePaths.supportTickets);

  String newRequestId() => _tickets.doc().id;

  Stream<SupportPage> watchInbox(SupportInbox inbox, String id, int limit) {
    final query = switch (inbox) {
      SupportInbox.mine => _tickets.where('openerUid', isEqualTo: id),
      SupportInbox.business => _tickets.where(
        'recipientBusinessId',
        isEqualTo: id,
      ),
      SupportInbox.support => _tickets.where('recipient', isEqualTo: 'support'),
    };
    return query
        .orderBy('updatedAt', descending: true)
        .limit(limit)
        .snapshots();
  }

  Stream<SupportDocument> watchTicket(String id) =>
      _tickets.doc(id).snapshots();

  Stream<SupportPage> watchMessages(String id, int limit) => _tickets
      .doc(id)
      .collection('messages')
      .orderBy('revision', descending: true)
      .limit(limit)
      .snapshots();

  Future<void> create(
    String id,
    String subject,
    String body,
    String? businessId,
  ) async {
    await _functions.httpsCallable('openSupportTicket').call({
      'ticketId': id,
      'subject': subject,
      'body': body,
      'businessId': ?businessId,
    });
  }

  Future<void> update(
    String id,
    String action, {
    String? messageId,
    String? body,
    int? revision,
  }) async {
    await _functions.httpsCallable('updateSupportTicket').call({
      'ticketId': id,
      'action': action,
      'messageId': ?messageId,
      'body': ?body,
      'revision': ?revision,
    });
  }
}
