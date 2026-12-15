import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../accounts.dart';
import '../../business_firebase.dart';
import '../../customer/data/customer_repository.dart';
import '../../customer/data/customer_experience_repository.dart';
import '../../firebase_options.dart';
import '../diagnostics/app_diagnostics.dart';
import '../diagnostics/firebase_crash_reporting.dart';

class FirebaseBootstrap {
  FirebaseBootstrap(this.diagnostics);

  static const _useEmulators = bool.fromEnvironment('USE_FIREBASE_EMULATORS');
  static const _emulatorProject = String.fromEnvironment(
    'FIREBASE_EMULATOR_PROJECT_ID',
    defaultValue: 'demo-account-portal',
  );
  static const _configuredEmulatorHost = String.fromEnvironment(
    'FIREBASE_EMULATOR_HOST',
  );
  static const _functionsRegion = String.fromEnvironment(
    'FIREBASE_FUNCTIONS_REGION',
    defaultValue: 'asia-south1',
  );
  static const _firestoreDatabase = String.fromEnvironment(
    'SUBBERRY_FIRESTORE_DATABASE',
    defaultValue: _useEmulators ? '(default)' : 'subberry-mumbai',
  );

  final AppDiagnostics diagnostics;
  Future<_FirebaseConnection>? _customerFirebase;
  Future<BusinessFirebase>? _businessSession;
  late final Future<CustomerExperienceRepository> customerExperience =
      _connectCustomerExperience();

  String get _emulatorHost => _configuredEmulatorHost.isNotEmpty
      ? _configuredEmulatorHost
      : defaultTargetPlatform == TargetPlatform.android
      ? '10.0.2.2'
      : '127.0.0.1';

  Future<AccountSession> connectCustomer() async {
    final connection = await _connectCustomerFirebase();
    return AccountSession(
      connection.auth,
      CustomerRepository(connection.firestore, diagnostics),
    );
  }

  Future<BusinessFirebase> connectBusiness() => _businessSession ??=
      _createBusinessSession().onError<Object>((error, stack) {
        _businessSession = null;
        Error.throwWithStackTrace(error, stack);
      });

  Future<BusinessFirebase> _createBusinessSession() async {
    final customer = await _connectCustomerFirebase();
    final connection = await _connect(
      appName: 'business',
      options: customer.app.options,
    );
    return BusinessFirebase(
      connection.auth,
      connection.firestore,
      _functionsFor(connection.app),
      diagnostics,
    );
  }

  Future<CustomerExperienceRepository> _connectCustomerExperience() async {
    final connection = await _connectCustomerFirebase();
    return FirebaseCustomerExperienceRepository(
      connection.firestore,
      _functionsFor(connection.app),
      diagnostics,
      catalogCacheKey: _useEmulators
          ? null
          : 'customer_catalog_v1_${connection.app.options.projectId}_$_firestoreDatabase',
      testMode:
          _useEmulators && connection.app.options.projectId.startsWith('demo-'),
      storageEmulator: _useEmulators
          ? Uri(scheme: 'http', host: _emulatorHost, port: 9199)
          : null,
    );
  }

  FirebaseFunctions _functionsFor(FirebaseApp app) {
    final functions = FirebaseFunctions.instanceFor(
      app: app,
      region: _functionsRegion,
    );
    if (_useEmulators) {
      functions.useFunctionsEmulator(
        _emulatorHost,
        5001,
        automaticHostMapping: false,
      );
    }
    return functions;
  }

  Future<_FirebaseConnection> _connectCustomerFirebase() =>
      _customerFirebase ??= _connect().onError<Object>((error, stack) {
        _customerFirebase = null;
        Error.throwWithStackTrace(error, stack);
      });

  Future<_FirebaseConnection> _connect({
    String? appName,
    FirebaseOptions? options,
  }) => diagnostics.trace(
    feature: 'startup',
    layer: 'firebase',
    operation: appName == null ? 'connectCustomer' : 'connectBusiness',
    action: (_) async {
      final app = await Firebase.initializeApp(
        name: appName,
        options: appName != null
            ? options
            : _useEmulators
            ? null
            : DefaultFirebaseOptions.currentPlatform,
        demoProjectId: appName == null && _useEmulators
            ? _emulatorProject
            : null,
      );
      final auth = FirebaseAuth.instanceFor(app: app);
      final firestore = FirebaseFirestore.instanceFor(
        app: app,
        databaseId: _firestoreDatabase,
      );
      if (_useEmulators) {
        final host = _emulatorHost;
        await auth.useAuthEmulator(host, 9099, automaticHostMapping: false);
        firestore.useFirestoreEmulator(host, 8080, automaticHostMapping: false);
      }
      if (appName == null) {
        await configureCrashReporting(diagnostics, useEmulators: _useEmulators);
      }
      return (app: app, auth: auth, firestore: firestore);
    },
  );
}

typedef _FirebaseConnection = ({
  FirebaseApp app,
  FirebaseAuth auth,
  FirebaseFirestore firestore,
});
