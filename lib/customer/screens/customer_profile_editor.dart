import 'package:flutter/material.dart';

import '../../accounts.dart';
import '../../portal_theme.dart' show validateName;
import '../customer_view_model.dart';

Future<void> editCustomerProfile(
  BuildContext context,
  CustomerViewModel model,
) => showDialog<void>(
  context: context,
  builder: (context) => _CustomerProfileEditor(model: model),
);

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
    child: AlertDialog(
      scrollable: true,
      title: const Text('Edit profile'),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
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
            TextFormField(
              initialValue: _mobile,
              enabled: !_saving,
              decoration: const InputDecoration(labelText: 'Mobile number'),
              autofillHints: const [AutofillHints.telephoneNumber],
              keyboardType: TextInputType.phone,
              validator: (value) => AccountProfile.validMobile(value ?? '')
                  ? null
                  : 'Enter a valid Indian mobile number.',
              onChanged: (value) => _mobile = value,
              onFieldSubmitted: (_) => _save(),
            ),
            if (_error != null) Text(_error!),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save'),
        ),
      ],
    ),
  );
}
