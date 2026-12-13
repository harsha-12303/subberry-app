import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import 'app_diagnostics.dart';

void installUnhandledErrorHandlers(AppDiagnostics diagnostics) {
  FlutterError.onError = (details) {
    diagnostics.failure(
      'app',
      'flutter',
      'frameworkError',
      details.exception,
      details.stack,
    );
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    diagnostics.failure(
      'app',
      'dart',
      'unhandledError',
      error,
      stack,
      fatal: true,
    );
    return true;
  };
}

Future<void> configureCrashReporting(
  AppDiagnostics diagnostics, {
  required bool useEmulators,
}) async {
  if (kIsWeb ||
      (defaultTargetPlatform != TargetPlatform.android &&
          defaultTargetPlatform != TargetPlatform.iOS)) {
    return;
  }
  final enabled =
      !useEmulators &&
      kReleaseMode &&
      const bool.fromEnvironment('ENABLE_CRASHLYTICS');
  try {
    final crashlytics = FirebaseCrashlytics.instance;
    await crashlytics.setCrashlyticsCollectionEnabled(enabled);
    if (enabled) {
      diagnostics.crashReporter = (event, stack) => crashlytics.recordError(
        _CrashReport(event.errorCode!),
        stack,
        reason: '${event.feature}.${event.operation}',
        information: event.toJson().entries.map(
          (entry) => '${entry.key}=${entry.value}',
        ),
        printDetails: false,
        fatal: event.fatal,
      );
    }
  } catch (error, stack) {
    diagnostics.failure(
      'startup',
      'crashlytics',
      'configure',
      error,
      stack,
      reportToCrashlytics: false,
    );
  }
}

class _CrashReport implements Exception {
  const _CrashReport(this.code);

  final String code;

  @override
  String toString() => 'Subberry application error ($code)';
}
