import 'package:flutter/material.dart';

import 'accounts.dart';
import 'auth_ui.dart';
import 'business_phone_form.dart';
import 'portal_theme.dart';
import 'subberry_theme.dart';
import 'welcome_page.dart';

typedef Authenticate = Future<void> Function({
  required String email,
  required String password,
  String? name,
});

IconData roleIcon(AccountRole role) => switch (role) {
  AccountRole.customer => Icons.person_outline_rounded,
  AccountRole.business => Icons.storefront_outlined,
};

enum _AccessMode { signIn, register, reset, finish }

class AccessPage extends StatefulWidget {
  const AccessPage({
    super.key,
    required this.authenticate,
    required this.resetPassword,
    required this.authenticateBusiness,
    required this.resetBusinessPassword,
    required this.authenticateBusinessMobile,
    this.signInWithGoogle,
    this.signInWithApple,
    this.emailToFinish,
    this.nameToFinish,
    this.finishProfile,
    this.signOut,
  });

  final Authenticate authenticate;
  final Future<void> Function(String email) resetPassword;
  final Future<void> Function(String mobile) authenticateBusinessMobile;
  final Future<void> Function(String email, String password)
  authenticateBusiness;
  final Future<void> Function(String email) resetBusinessPassword;
  final Future<void> Function()? signInWithGoogle;
  final Future<void> Function()? signInWithApple;
  final String? emailToFinish;
  final String? nameToFinish;
  final Future<void> Function(String name)? finishProfile;
  final Future<void> Function()? signOut;

  @override
  State<AccessPage> createState() => _AccessPageState();
}

class _AccessPageState extends State<AccessPage> {
  late final _name = TextEditingController(text: widget.nameToFinish);
  final _email = TextEditingController();
  final _password = TextEditingController();
  var _form = GlobalKey<FormState>();
  AccountRole? _selectedRole;
  late _AccessMode _mode = widget.finishProfile == null
      ? _AccessMode.signIn
      : _AccessMode.finish;
  bool _busy = false;
  bool _hidePassword = true;
  bool _businessEmail = false;
  String? _error;
  String? _confirmation;

  AccountRole get _role => _selectedRole ?? AccountRole.customer;
  bool get _isBusiness => _role == AccountRole.business;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _changeForm({required _AccessMode mode}) {
    FocusScope.of(context).unfocus();
    setState(() {
      _mode = mode;
      _form = GlobalKey<FormState>();
      _password.clear();
      _hidePassword = true;
      _error = null;
      _confirmation = null;
    });
  }

  void _returnToWelcome() {
    FocusScope.of(context).unfocus();
    setState(() {
      _selectedRole = null;
      _mode = _AccessMode.signIn;
      _form = GlobalKey<FormState>();
      _name.clear();
      _email.clear();
      _password.clear();
      _hidePassword = true;
      _businessEmail = false;
      _error = null;
      _confirmation = null;
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _confirmation = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = accountError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final email = _email.text.trim();
    await _run(() async {
      switch (_mode) {
        case _AccessMode.reset:
          await (_isBusiness
              ? widget.resetBusinessPassword
              : widget.resetPassword)(email);
          if (!mounted) return;
          setState(
            () => _confirmation =
                'If an account uses $email, a reset link will arrive by email.',
          );
        case _AccessMode.finish:
          await widget.finishProfile!(_name.text.trim());
        case _AccessMode.signIn:
        case _AccessMode.register:
          if (_isBusiness) {
            await widget.authenticateBusiness(email, _password.text);
          } else {
            await widget.authenticate(
              email: email,
              password: _password.text,
              name: _mode == _AccessMode.register ? _name.text.trim() : null,
            );
          }
      }
    });
  }

  void _openBusinessEmailLogin() {
    _businessEmail = true;
    _changeForm(mode: _AccessMode.signIn);
  }

  @override
  Widget build(BuildContext context) {
    final canChooseAccount = _mode != _AccessMode.finish;
    if (canChooseAccount && _selectedRole == null) {
      return WelcomePage(
        onSelect: (role) => setState(() => _selectedRole = role),
      );
    }
    return PopScope<Object?>(
      canPop: !canChooseAccount && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && canChooseAccount && !_busy) _returnToWelcome();
      },
      child: _isBusiness && !_businessEmail && canChooseAccount
          ? BusinessPhoneForm(
              onBack: _returnToWelcome,
              onEmailSignIn: _openBusinessEmailLogin,
              onLogin: (mobile) =>
                  _run(() => widget.authenticateBusinessMobile(mobile)),
              busy: _busy,
              error: _error,
            )
          : _buildAccessForm(canChooseAccount),
    );
  }

  Widget _buildAccessForm(bool canChooseAccount) => AuthPageScaffold(
    header: AuthBrandBanner(onBack: canChooseAccount ? _returnToWelcome : null),
    content: AuthCard(child: _buildForm()),
  );

  Widget _buildForm() {
    final title = switch (_mode) {
      _AccessMode.signIn =>
        _isBusiness ? 'Business Email Login' : 'Customer Sign In',
      _AccessMode.register => 'Create customer account',
      _AccessMode.reset => 'Reset your password',
      _AccessMode.finish => 'Complete your profile',
    };
    final buttonLabel = switch (_mode) {
      _AccessMode.signIn => 'Sign in',
      _AccessMode.register => 'Create account',
      _AccessMode.reset => 'Send reset link',
      _AccessMode.finish => 'Save profile',
    };
    final showSocial =
        !_isBusiness &&
        (_mode == _AccessMode.signIn || _mode == _AccessMode.register) &&
        (widget.signInWithGoogle != null || widget.signInWithApple != null);
    return AutofillGroup(
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: authTitleStyle),
            if (_mode == _AccessMode.signIn) ...[
              const SizedBox(height: 7),
              Text(
                _isBusiness
                    ? 'Sign in with your email address and password.'
                    : 'Access your account to continue.',
                style: const TextStyle(
                  color: SubberryPalette.muted,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            ],
            if (_mode == _AccessMode.reset ||
                (_mode == _AccessMode.finish &&
                    widget.emailToFinish != null)) ...[
              const SizedBox(height: 9),
              Text(
                _mode == _AccessMode.reset
                    ? 'Enter your account email to receive a password reset link.'
                    : widget.emailToFinish!,
                style: const TextStyle(color: SubberryPalette.muted),
              ),
            ],
            const SizedBox(height: 21),
            if (_error != null) ...[
              PortalNotice(_error!),
              const SizedBox(height: 12),
            ],
            if ((_mode == _AccessMode.register && !_isBusiness) ||
                _mode == _AccessMode.finish) ...[
              TextFormField(
                controller: _name,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: 'Full name'),
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                validator: (value) =>
                    validateName(value, AccountRole.customer.nameLabel),
                textInputAction: _mode == _AccessMode.finish
                    ? TextInputAction.done
                    : TextInputAction.next,
                onFieldSubmitted: _mode == _AccessMode.finish
                    ? (_) => _submit()
                    : null,
              ),
              if (_mode != _AccessMode.finish) const SizedBox(height: 14),
            ],
            if (_mode != _AccessMode.finish)
              TextFormField(
                controller: _email,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: 'Email address',
                  prefixIcon: Icon(Icons.mail_outline_rounded),
                ),
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                validator: validateEmail,
                textInputAction: _mode == _AccessMode.reset
                    ? TextInputAction.done
                    : TextInputAction.next,
                onFieldSubmitted: _mode == _AccessMode.reset
                    ? (_) => _submit()
                    : null,
              ),
            if (_mode == _AccessMode.signIn ||
                _mode == _AccessMode.register) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: _password,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: 'Password',
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    tooltip: _hidePassword ? 'Show password' : 'Hide password',
                    onPressed: _busy
                        ? null
                        : () => setState(() => _hidePassword = !_hidePassword),
                    icon: Icon(
                      _hidePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                obscureText: _hidePassword,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: [
                  _mode == _AccessMode.register
                      ? AutofillHints.newPassword
                      : AutofillHints.password,
                ],
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Enter your password.';
                  }
                  if (_mode == _AccessMode.register && value.length < 6) {
                    return 'Use at least 6 characters.';
                  }
                  return null;
                },
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
              ),
            ],
            if (_mode == _AccessMode.signIn)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _busy
                      ? null
                      : () => _changeForm(mode: _AccessMode.reset),
                  child: const Text('Forgot password?'),
                ),
              )
            else
              const SizedBox(height: 18),
            if (_confirmation != null) ...[
              PortalNotice(_confirmation!, isError: false),
              const SizedBox(height: 12),
            ],
            AuthPrimaryButton(
              label: buttonLabel,
              onPressed: _submit,
              busy: _busy,
            ),
            const SizedBox(height: 10),
            if (showSocial) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  children: [
                    Expanded(child: Divider(color: SubberryPalette.line)),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        'or',
                        style: TextStyle(color: SubberryPalette.muted),
                      ),
                    ),
                    Expanded(child: Divider(color: SubberryPalette.line)),
                  ],
                ),
              ),
              if (widget.signInWithGoogle case final google?)
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _run(google),
                  icon: Image.asset(
                    'assets/google_g.png',
                    width: 18,
                    height: 18,
                  ),
                  label: const Text('Continue with Google'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    foregroundColor: SubberryPalette.navy,
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: SubberryPalette.line),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              if (widget.signInWithApple case final apple?) ...[
                if (widget.signInWithGoogle != null) const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _run(apple),
                  icon: const Icon(Icons.apple, size: 20),
                  label: const Text('Sign in with Apple'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.black,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ],
            ],
            if (!_isBusiness || _mode != _AccessMode.signIn)
              Center(
                child: TextButton(
                  onPressed: _busy
                      ? null
                      : switch (_mode) {
                          _AccessMode.finish => () => _run(widget.signOut!),
                          _AccessMode.signIn => () => _changeForm(
                            mode: _AccessMode.register,
                          ),
                          _ => () => _changeForm(mode: _AccessMode.signIn),
                        },
                  child: Text(switch (_mode) {
                    _AccessMode.finish => 'Sign out',
                    _AccessMode.signIn => 'Create an account',
                    _ => 'Back to sign in',
                  }),
                ),
              ),
            if (_isBusiness)
              TextButton(
                onPressed: _busy
                    ? null
                    : () {
                        _businessEmail = false;
                        _changeForm(mode: _AccessMode.signIn);
                      },
                child: const Text('Use demo code instead'),
              ),
          ],
        ),
      ),
    );
  }
}
