import 'package:flutter/material.dart';

import 'access_page.dart';
import 'accounts.dart';
import 'portal_theme.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    required this.email,
    required this.profile,
    required this.saveName,
    required this.signOut,
  });

  final String email;
  final AccountProfile profile;
  final Future<void> Function(String name) saveName;
  final Future<void> Function() signOut;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _form = GlobalKey<FormState>();
  late String _savedName = widget.profile.name;
  late final _name = TextEditingController(text: _savedName);
  bool _saving = false;
  bool _signingOut = false;
  bool _saved = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (_saving ||
        _signingOut ||
        name == _savedName ||
        !_form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _saved = false;
      _error = null;
    });
    try {
      await widget.saveName(name);
      if (!mounted) return;
      _name.text = name;
      setState(() {
        _savedName = name;
        _saved = true;
      });
    } catch (error) {
      if (mounted) setState(() => _error = accountError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() {
      _signingOut = true;
      _error = null;
    });
    try {
      await widget.signOut();
    } catch (error) {
      if (mounted) setState(() => _error = accountError(error));
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.profile.role;
    return PortalScaffold(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 610),
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: portalSurface,
              border: Border.all(color: portalLine),
              borderRadius: BorderRadius.circular(24),
            ),
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: portalAccentTint,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(roleIcon(role), color: portalInk),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    '${role.label} profile',
                    style: const TextStyle(
                      fontSize: 29,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.7,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    widget.email,
                    style: const TextStyle(color: portalMuted),
                  ),
                  const SizedBox(height: 24),
                  TextFormField(
                    controller: _name,
                    enabled: !_saving && !_signingOut,
                    decoration: InputDecoration(labelText: role.nameLabel),
                    validator: (value) => validateName(value, role.nameLabel),
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _save(),
                    onChanged: (_) => setState(() {
                      _saved = false;
                      _error = null;
                    }),
                  ),
                  const SizedBox(height: 16),
                  if (_error != null) ...[
                    PortalNotice(_error!),
                    const SizedBox(height: 12),
                  ],
                  if (_saved) ...[
                    const PortalNotice('Profile saved.', isError: false),
                    const SizedBox(height: 12),
                  ],
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      PortalButton(
                        label: 'Save changes',
                        busy: _saving,
                        onPressed:
                            _signingOut || _name.text.trim() == _savedName
                            ? null
                            : _save,
                      ),
                      TextButton.icon(
                        onPressed: _signingOut ? null : _signOut,
                        icon: const Icon(Icons.logout_rounded, size: 18),
                        label: Text(_signingOut ? 'Signing out…' : 'Sign out'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
