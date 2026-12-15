import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

enum DiagnosticStatus { started, succeeded, failed }

class DiagnosticEvent {
  const DiagnosticEvent({
    required this.feature,
    required this.layer,
    required this.operation,
    required this.traceId,
    required this.status,
    this.errorCode,
    this.durationMs,
    this.fatal = false,
  });

  final String feature;
  final String layer;
  final String operation;
  final String traceId;
  final DiagnosticStatus status;
  final String? errorCode;
  final int? durationMs;
  final bool fatal;

  Map<String, Object> toJson() => {
    'feature': feature,
    'layer': layer,
    'operation': operation,
    'traceId': traceId,
    'status': status.name,
    'errorCode': ?errorCode,
    'durationMs': ?durationMs,
    if (fatal) 'fatal': true,
  };
}

typedef CrashReporter = Future<void> Function(DiagnosticEvent, StackTrace?);

class AppDiagnostics {
  AppDiagnostics({void Function(DiagnosticEvent)? write})
    : _write = write ?? _writeToDeveloperLog;

  final void Function(DiagnosticEvent) _write;
  final _random = Random.secure();
  CrashReporter? crashReporter;

  String _newTraceId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  Future<T> trace<T>({
    required String feature,
    required String layer,
    required String operation,
    required Future<T> Function(String traceId) action,
  }) async {
    final traceId = _newTraceId();
    final stopwatch = Stopwatch()..start();
    DiagnosticEvent event(DiagnosticStatus status) => DiagnosticEvent(
      feature: feature,
      layer: layer,
      operation: operation,
      traceId: traceId,
      status: status,
      durationMs: status == DiagnosticStatus.started
          ? null
          : stopwatch.elapsedMilliseconds,
    );
    _write(event(DiagnosticStatus.started));
    try {
      final value = await action(traceId);
      _write(event(DiagnosticStatus.succeeded));
      return value;
    } catch (error, stack) {
      failure(
        feature,
        layer,
        operation,
        error,
        stack,
        traceId: traceId,
        durationMs: stopwatch.elapsedMilliseconds,
      );
      rethrow;
    }
  }

  void failure(
    String feature,
    String layer,
    String operation,
    Object error,
    StackTrace? stack, {
    String? traceId,
    int? durationMs,
    bool fatal = false,
    bool reportToCrashlytics = true,
  }) {
    final event = DiagnosticEvent(
      feature: feature,
      layer: layer,
      operation: operation,
      traceId: traceId ?? _newTraceId(),
      status: DiagnosticStatus.failed,
      errorCode: _errorCode(error),
      durationMs: durationMs,
      fatal: fatal,
    );
    _write(event);
    final reporter = crashReporter;
    if (reporter != null &&
        reportToCrashlytics &&
        (fatal ||
            const {
              'unexpected',
              'internal',
              'data-loss',
            }.contains(event.errorCode))) {
      unawaited(_report(reporter, event, stack));
    }
  }

  Future<void> _report(
    CrashReporter reporter,
    DiagnosticEvent event,
    StackTrace? stack,
  ) async {
    try {
      await reporter(event, stack);
    } catch (error, trace) {
      failure(
        'diagnostics',
        'crashlytics',
        'recordError',
        error,
        trace,
        traceId: event.traceId,
        reportToCrashlytics: false,
      );
    }
  }

  static String _errorCode(Object error) => switch (error) {
    FirebaseException(:final code) when _firebaseCode.hasMatch(code) => code,
    TimeoutException() => 'timeout',
    FormatException() => 'invalid-data',
    _ => 'unexpected',
  };

  static final _firebaseCode = RegExp(r'^[a-z][a-z0-9-]{0,49}$');

  static void _writeToDeveloperLog(DiagnosticEvent event) {
    final message = jsonEncode(event.toJson());
    developer.log(
      message,
      name: 'subberry.diagnostics',
      level: event.status == DiagnosticStatus.failed ? 1000 : 800,
    );
    if (kDebugMode && const bool.fromEnvironment('SUBBERRY_TRACE_TIMINGS')) {
      debugPrint('subberry.timing $message');
    }
  }
}
