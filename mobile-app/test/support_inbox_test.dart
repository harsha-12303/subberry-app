import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:customer_business_portal/support/support_repository.dart';
import 'package:customer_business_portal/support/support_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('My Queries shows an empty inbox after a successful retry', (
    tester,
  ) async {
    final repository = _SupportRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: SupportInboxScreen(repository: repository, uid: 'customer'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Could not load queries.'), findsOneWidget);
    expect(find.text('No queries yet.'), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text('My Queries'), findsOneWidget);
    expect(find.text('No queries yet.'), findsOneWidget);
    expect(find.text('Could not load queries.'), findsNothing);
  });
}

class _SupportRepository implements SupportRepository {
  int _attempts = 0;

  @override
  Stream<SupportPage> watchInbox(SupportInbox inbox, String id, int limit) =>
      _attempts++ == 0
      ? Stream.error(StateError('Inbox unavailable'))
      : Stream.value(_EmptySupportPage());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EmptySupportPage implements QuerySnapshot<Map<String, dynamic>> {
  @override
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get docs => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
