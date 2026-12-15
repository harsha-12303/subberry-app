import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'auth_ui.dart';
import 'portal_theme.dart';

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
    header: AuthFormHeader(
      onBack: widget.onBack,
      busy: widget.busy,
      title: _showCode ? 'Verification code' : 'Welcome, partner.',
      subtitle: _showCode
          ? 'This demo fills in the code locally. No SMS is sent.'
          : 'Sign in with your business mobile number.',
    ),
    content: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            key: const ValueKey('business-phone'),
            controller: _phone,
            enabled: !_showCode && !widget.busy,
            decoration: const InputDecoration(
              labelText: 'Mobile number',
              hintText: '98765 43210',
              prefixIcon: Padding(
                padding: EdgeInsetsDirectional.only(start: 14, end: 10),
                child: Text(
                  '+91',
                  style: TextStyle(
                    color: authInk,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              prefixIconConstraints: BoxConstraints(),
            ),
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumberNational],
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
            validator: (value) => RegExp(r'^[6-9]\d{9}$').hasMatch(value ?? '')
                ? null
                : 'Enter a valid 10-digit Indian mobile number.',
          ),
          if (_showCode) ...[
            Align(
              alignment: AlignmentDirectional.centerEnd,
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
                prefixIcon: Icon(
                  Icons.lock_outline_rounded,
                  size: authIconSize,
                ),
              ),
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
              validator: (value) =>
                  value == _demoCode ? null : 'Enter the demo code $_demoCode.',
            ),
          ],
          if (widget.error case final error?) ...[
            const SizedBox(height: 12),
            PortalNotice(error),
          ],
          const SizedBox(height: 16),
          AuthPrimaryButton(
            label: _showCode ? 'Login' : 'Get OTP',
            onPressed: _submit,
            busy: widget.busy,
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: widget.busy ? null : widget.onEmailSignIn,
            style: authSecondaryButtonStyle(),
            icon: const Icon(Icons.mail_outline_rounded, size: authIconSize),
            label: const Text('Sign in with email'),
          ),
        ],
      ),
    ),
  );
}
