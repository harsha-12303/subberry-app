import 'dart:convert';

import 'package:customer_business_portal/core/diagnostics/app_diagnostics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'a Firebase failure and retry have safe errors and distinct traces',
    () async {
      final events = <DiagnosticEvent>[];
      final diagnostics = AppDiagnostics(write: events.add);
      final interruption = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
        message: 'Private payload for customer@example.test',
      );
      Future<int> save(Future<int> Function(String) action) =>
          diagnostics.trace(
            feature: 'memberships',
            layer: 'firestore',
            operation: 'saveBusinessPlan',
            action: action,
          );

      await expectLater(
        save((_) async => throw interruption),
        throwsA(same(interruption)),
      );
      expect(
        await save((traceId) async {
          expect(traceId, matches(r'^[a-f0-9]{32}$'));
          return 100;
        }),
        100,
      );

      expect(events.map((event) => event.status), [
        DiagnosticStatus.started,
        DiagnosticStatus.failed,
        DiagnosticStatus.started,
        DiagnosticStatus.succeeded,
      ]);
      expect(events[1].errorCode, 'unavailable');
      expect(events[1].traceId, events[0].traceId);
      expect(events[3].traceId, events[2].traceId);
      expect(events[3].traceId, isNot(events[0].traceId));
      expect(
        jsonEncode(events.map((event) => event.toJson()).toList()),
        isNot(contains('customer@example.test')),
      );
    },
  );

  test('unexpected errors send safe metadata to the crash reporter', () async {
    final reports = <DiagnosticEvent>[];
    final diagnostics = AppDiagnostics(write: (_) {})
      ..crashReporter = (event, _) async => reports.add(event);

    diagnostics.failure(
      'app',
      'dart',
      'unhandledError',
      StateError('private value'),
      StackTrace.current,
      fatal: true,
    );
    expect(reports.single.fatal, isTrue);
    expect(reports.single.errorCode, 'unexpected');
    expect(
      jsonEncode(reports.single.toJson()),
      isNot(contains('private value')),
    );
  });
}
