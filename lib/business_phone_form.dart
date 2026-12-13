import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'auth_ui.dart';
import 'portal_theme.dart';
import 'subberry_theme.dart';

const _demoCode = '123456';

class BusinessPhoneForm extends StatefulWidget {
  const BusinessPhoneForm({
    super.key,
    required this.onBack,
    required this.onEmailSignIn,
    required this.onLogin,
    required this.busy,
    this.error,
  });

  final VoidCallback onBack;
  final VoidCallback onEmailSignIn;
  final Future<void> Function(String mobile) onLogin;
  final bool busy;
  final String? error;

  @override
  State<BusinessPhoneForm> createState() => _BusinessPhoneFormState();
}

class _BusinessPhoneFormState extends State<BusinessPhoneForm> {
  final _form = GlobalKey<FormState>();
  final _phone = TextEditingController();
  final _code = TextEditingController();
  bool _showCode = false;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (widget.busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    if (_showCode) {
      await widget.onLogin(_phone.text);
      return;
    }
    _code.text = _demoCode;
    setState(() => _showCode = true);
  }

  @override
  Widget build(BuildContext context) => AuthPageScaffold(
    header: AuthBrandBanner(onBack: widget.busy ? null : widget.onBack),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Form(
          key: _form,
          child: AuthCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _showCode ? 'Verification code' : 'Business Login',
                  style: authTitleStyle,
                ),
                const SizedBox(height: 7),
                Text(
                  _showCode
                      ? 'Enter the demo code to continue.'
                      : 'Welcome, business owner',
                  style: const TextStyle(
                    color: SubberryPalette.navy,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _showCode
                      ? 'This demo fills in the code locally; no SMS is sent.'
                      : 'Enter your mobile number to continue.',
                  style: const TextStyle(
                    color: SubberryPalette.muted,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 20),
                TextFormField(
                  key: const ValueKey('business-phone'),
                  controller: _phone,
                  enabled: !_showCode && !widget.busy,
                  decoration: const InputDecoration(
                    labelText: 'Mobile number',
                    prefixIcon: Padding(
                      padding: EdgeInsets.only(left: 12, right: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.phone_outlined),
                          SizedBox(width: 9),
                          Text(
                            '+91',
                            style: TextStyle(
                              color: SubberryPalette.navy,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                    prefixIconConstraints: BoxConstraints(minHeight: 48),
                  ),
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumberNational],
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _submit(),
                  validator: (value) =>
                      RegExp(r'^[6-9]\d{9}$').hasMatch(value ?? '')
                      ? null
                      : 'Enter a valid 10-digit Indian mobile number.',
                ),
                if (_showCode) ...[
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: widget.busy
                          ? null
                          : () => setState(() {
                              _showCode = false;
                              _code.clear();
                            }),
                      child: const Text('Change number'),
                    ),
                  ),
                  TextFormField(
                    key: const ValueKey('business-otp'),
                    controller: _code,
                    enabled: !widget.busy,
                    decoration: const InputDecoration(
                      labelText: 'Demo verification code',
                      prefixIcon: Icon(Icons.lock_outline_rounded),
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _submit(),
                    validator: (value) => value == _demoCode
                        ? null
                        : 'Enter the demo code $_demoCode.',
                  ),
                ],
                if (widget.error case final error?) ...[
                  const SizedBox(height: 12),
                  PortalNotice(error),
                ],
                const SizedBox(height: 20),
                AuthPrimaryButton(
                  label: _showCode ? 'Login' : 'Get OTP',
                  onPressed: _submit,
                  busy: widget.busy,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        AuthSecondaryButton(
          icon: Icons.email_outlined,
          title: 'Email login',
          subtitle: 'Sign in with your email and password.',
          onPressed: widget.busy ? null : widget.onEmailSignIn,
        ),
      ],
    ),
  );
}
