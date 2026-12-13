import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'access_page.dart';
import 'accounts.dart';
import 'business/business_page.dart';
import 'business_firebase.dart';
import 'core/diagnostics/app_diagnostics.dart';
import 'core/diagnostics/firebase_crash_reporting.dart';
import 'core/firebase/firebase_bootstrap.dart';
import 'customer/data/customer_experience_repository.dart';
import 'customer/screens/customer_shell.dart';
import 'portal_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final diagnostics = AppDiagnostics();
  installUnhandledErrorHandlers(diagnostics);
  runApp(AccountPortal(bootstrap: FirebaseBootstrap(diagnostics)));
}

class AccountPortal extends StatefulWidget {
  const AccountPortal({super.key, required this.bootstrap});

  final FirebaseBootstrap bootstrap;

  @override
  State<AccountPortal> createState() => _AccountPortalState();
}

class _AccountPortalState extends State<AccountPortal> {
  late Future<AccountSession> _connection = widget.bootstrap.connectCustomer();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Subberry',
      debugShowCheckedModeBanner: false,
      theme: portalTheme(),
      home: FutureBuilder<AccountSession>(
        future: _connection,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _PortalStatus(
              message: 'Couldn’t connect to Firebase.',
              retry: () => setState(
                () => _connection = widget.bootstrap.connectCustomer(),
              ),
            );
          }
          if (!snapshot.hasData) return const _PortalStatus();
          return _SessionGate(
            accounts: snapshot.requireData,
            bootstrap: widget.bootstrap,
          );
        },
      ),
    );
  }
}

class _SessionGate extends StatefulWidget {
  const _SessionGate({required this.accounts, required this.bootstrap});

  final AccountSession accounts;
  final FirebaseBootstrap bootstrap;

  @override
  State<_SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<_SessionGate> {
  late final StreamSubscription<User?> _authSubscription;
  StreamSubscription<User?>? _businessAuthSubscription;
  User? _user;
  User? _businessUser;
  BusinessFirebase? _business;
  AccountProfile? _profile;
  bool _loading = true;
  bool _loadingBusiness = true;
  bool _authenticating = false;
  String? _error;
  int _loadId = 0;

  AccountSession get _accounts => widget.accounts;

  @override
  void initState() {
    super.initState();
    _authSubscription = _accounts.authChanges.listen(
      (user) {
        // A form submission checks the selected role before allowing navigation.
        if (_authenticating || user?.uid != _accounts.currentUser?.uid) return;
        if (!_loading && _user?.uid == user?.uid) return;
        unawaited(_load(user));
      },
      onError: (Object error, StackTrace stack) {
        widget.bootstrap.diagnostics.failure(
          'customer',
          'auth',
          'observeSession',
          error,
          stack,
        );
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = accountError(error);
        });
      },
    );
    unawaited(_listenToBusiness());
  }

  Future<void> _listenToBusiness() async {
    try {
      await _connectBusiness();
    } catch (error, stack) {
      widget.bootstrap.diagnostics.failure(
        'business',
        'auth',
        'initializeSession',
        error,
        stack,
      );
      if (mounted) setState(() => _loadingBusiness = false);
    }
  }

  Future<BusinessFirebase> _connectBusiness() async {
    final business = await widget.bootstrap.connectBusiness();
    if (!mounted || identical(_business, business)) return business;
    _business = business;
    _businessAuthSubscription = business.auth.authStateChanges().listen(
      (user) {
        if (!mounted) return;
        setState(() {
          _businessUser = user;
          _loadingBusiness = false;
        });
      },
      onError: (Object error, StackTrace stack) {
        widget.bootstrap.diagnostics.failure(
          'business',
          'auth',
          'observeSession',
          error,
          stack,
        );
        if (mounted) setState(() => _loadingBusiness = false);
      },
    );
    return business;
  }

  @override
  void dispose() {
    unawaited(_authSubscription.cancel());
    unawaited(_businessAuthSubscription?.cancel());
    super.dispose();
  }

  Future<void> _load(User? user) async {
    final id = ++_loadId;
    setState(() {
      _user = user;
      _profile = null;
      _error = null;
      _loading = user != null;
    });
    if (user == null) return;
    try {
      final profile = await _accounts.readProfile(user.uid);
      if (!mounted || id != _loadId) return;
      if (profile?.role == AccountRole.business) {
        await _accounts.signOut();
        if (mounted && id == _loadId) await _load(null);
        return;
      }
      setState(() {
        _profile = profile;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || id != _loadId) return;
      setState(() {
        _error = accountError(error);
        _loading = false;
      });
    }
  }

  Future<void> _authenticate({
    required String email,
    required String password,
    String? name,
  }) => _openCustomerSession(
    () => _accounts.authenticate(email: email, password: password, name: name),
  );

  Future<void> _openCustomerSession(
    Future<(User, AccountProfile?)?> Function() authenticate,
  ) async {
    _authenticating = true;
    try {
      final result = await authenticate();
      if (result == null) return;
      final (user, profile) = result;
      if (!mounted || _accounts.currentUser?.uid != user.uid) return;
      setState(() {
        _user = user;
        _profile = profile;
      });
    } finally {
      _authenticating = false;
      if (mounted && _user?.uid != _accounts.currentUser?.uid) {
        unawaited(_load(_accounts.currentUser));
      }
    }
  }

  Future<void> _authenticateBusiness(String email, String password) async =>
      (await _connectBusiness()).authenticate(email, password, register: false);

  Future<void> _resetBusinessPassword(String email) async {
    try {
      await (await _connectBusiness()).auth.sendPasswordResetEmail(
        email: email,
      );
    } on FirebaseAuthException catch (error) {
      if (error.code != 'user-not-found') rethrow;
    }
  }

  Future<void> _finishProfile(String name) async {
    final uid = _user!.uid;
    final profile = await _accounts.createCustomerProfile(uid: uid, name: name);
    if (!mounted || uid != _user?.uid) return;
    setState(() {
      _profile = profile;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || (_user == null && _loadingBusiness)) {
      return const _PortalStatus();
    }
    if (_error case final message?) {
      return _PortalStatus(
        message: message,
        retry: () => _load(_accounts.currentUser),
        signOut: _user == null ? null : _accounts.signOut,
      );
    }

    final user = _user;
    final businessUser = _businessUser;
    final business = _business;
    if (user == null && businessUser != null && business != null) {
      return BusinessPage(
        key: ValueKey(businessUser.uid),
        user: businessUser,
        connection: business,
      );
    }
    final profile = _profile;
    if (user != null && profile != null) {
      return FutureBuilder<CustomerExperienceRepository>(
        future: widget.bootstrap.customerExperience,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _PortalStatus(
              message: 'Couldn’t open the customer area.',
              signOut: _accounts.signOut,
            );
          }
          if (!snapshot.hasData) return const _PortalStatus();
          return CustomerShell(
            key: ValueKey(user.uid),
            repository: snapshot.requireData,
            uid: user.uid,
            profile: AccountProfile(
              role: profile.role,
              name: profile.name,
              email: profile.email.isEmpty ? user.email ?? '' : profile.email,
              mobile: profile.mobile,
            ),
            photo: user.photoURL ?? '',
            saveProfile: (updated) =>
                _accounts.updateProfile(user.uid, updated),
            signOut: _accounts.signOut,
          );
        },
      );
    }

    return AccessPage(
      key: ValueKey(user?.uid),
      authenticate: _authenticate,
      authenticateBusinessMobile: (mobile) async =>
          (await _connectBusiness()).authenticateMobile(mobile),
      authenticateBusiness: _authenticateBusiness,
      resetBusinessPassword: _resetBusinessPassword,
      resetPassword: _accounts.resetPassword,
      signInWithGoogle: () => _openCustomerSession(_accounts.signInWithGoogle),
      signInWithApple: defaultTargetPlatform == TargetPlatform.iOS
          ? () => _openCustomerSession(_accounts.signInWithApple)
          : null,
      emailToFinish: user?.email,
      nameToFinish: user?.displayName,
      finishProfile: user == null ? null : _finishProfile,
      signOut: _accounts.signOut,
    );
  }
}

class _PortalStatus extends StatelessWidget {
  const _PortalStatus({this.message, this.retry, this.signOut});

  final String? message;
  final VoidCallback? retry;
  final Future<void> Function()? signOut;

  @override
  Widget build(BuildContext context) {
    return PortalScaffold(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 36),
            child: message == null
                ? const CircularProgressIndicator(
                    semanticsLabel: 'Loading Subberry',
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PortalNotice(message!),
                      const SizedBox(height: 16),
                      PortalButton(label: 'Try again', onPressed: retry),
                      if (signOut != null)
                        TextButton(
                          onPressed: () async {
                            try {
                              await signOut!();
                            } catch (error) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(accountError(error))),
                                );
                              }
                            }
                          },
                          child: const Text('Sign out'),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
