import 'package:flutter/material.dart';

import '../../accounts.dart';
import '../../portal_theme.dart' show validateName;
import '../customer_view_model.dart';
import 'customer_components.dart';

Future<void> editCustomerProfile(
  BuildContext context,
  CustomerViewModel model,
) => Navigator.of(context)
    .push<void>(customerRoute(context, _CustomerProfileEditor(model: model)));

class _CustomerProfileEditor extends StatefulWidget {
  const _CustomerProfileEditor({required this.model});

  final CustomerViewModel model;

  @override
  State<_CustomerProfileEditor> createState() => _CustomerProfileEditorState();
}

class _CustomerProfileEditorState extends State<_CustomerProfileEditor> {
  final _form = GlobalKey<FormState>();
  late String _name = widget.model.profile.name;
  late String _email = widget.model.profile.email;
  late String _mobile = widget.model.profile.mobile;
  late String _location = widget.model.profile.location;
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.model.updateProfile(
        AccountProfile(
          role: AccountRole.customer,
          name: _name.trim(),
          email: _email.trim(),
          mobile: AccountProfile.cleanMobile(_mobile),
          location: _location.trim(),
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = accountError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('Edit profile')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  initialValue: _name,
                  enabled: !_saving,
                  decoration: const InputDecoration(labelText: 'Full name'),
                  autofillHints: const [AutofillHints.name],
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  validator: (value) => validateName(value, 'Full name'),
                  onChanged: (value) => _name = value,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: _email,
                  enabled: !_saving,
                  decoration: const InputDecoration(labelText: 'Email address'),
                  autofillHints: const [AutofillHints.email],
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  validator: (value) =>
                      AccountProfile.validEmail(value?.trim() ?? '')
                      ? null
                      : 'Enter a valid email address.',
                  onChanged: (value) => _email = value,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: _mobile,
                  enabled: !_saving,
                  decoration: const InputDecoration(labelText: 'Mobile number'),
                  autofillHints: const [AutofillHints.telephoneNumber],
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  validator: (value) => AccountProfile.validMobile(value ?? '')
                      ? null
                      : 'Enter a valid Indian mobile number.',
                  onChanged: (value) => _mobile = value,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: _location,
                  enabled: !_saving,
                  decoration: const InputDecoration(
                    labelText: 'Location',
                    hintText: 'City or area',
                  ),
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  validator: (value) =>
                      AccountProfile.validLocation(value ?? '')
                      ? null
                      : 'Enter a location of up to ${AccountProfile.maxLocationLength} characters.',
                  onChanged: (value) => _location = value,
                  onFieldSubmitted: (_) => _save(),
                ),
                if (_error case final error?) ...[
                  const SizedBox(height: 12),
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? 'Saving…' : 'Save'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
