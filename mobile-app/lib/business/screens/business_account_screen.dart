import 'package:flutter/material.dart';

import 'business_module_components.dart';

class BusinessAccountScreen extends StatefulWidget {
  const BusinessAccountScreen({
    super.key,
    required this.roleLabel,
    required this.onSignOut,
    this.name,
    this.email,
    this.loadRegisteredContact,
    this.phoneNumber,
    this.businessId,
    this.onSupport,
  });

  final String roleLabel;
  final Future<void> Function() onSignOut;
  final String? name;
  final String? email;
  final Future<({String? name, String? email})> Function()?
  loadRegisteredContact;
  final String? phoneNumber;
  final String? businessId;
  final VoidCallback? onSupport;

  @override
  State<BusinessAccountScreen> createState() => _BusinessAccountScreenState();
}

class _BusinessAccountScreenState extends State<BusinessAccountScreen> {
  bool _signingOut = false;
  late var _registeredContact = widget.loadRegisteredContact?.call();

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('Are you sure you want to sign out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _signingOut = true);
    try {
      await widget.onSignOut();
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business sign out',
        ),
      );
      if (!mounted) return;
      setState(() => _signingOut = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign out failed. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => BusinessDetailSheet(
    title: 'Profile',
    child: FutureBuilder<({String? name, String? email})>(
      future: _registeredContact,
      builder: (context, snapshot) {
        final fallback = switch (snapshot.connectionState) {
          ConnectionState.waiting => 'Loading…',
          _ when snapshot.hasError => 'Unavailable',
          _ => 'Not provided',
        };
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BusinessDetailRow(
                'Name',
                _displayValue(
                  widget.name ?? snapshot.data?.name,
                  fallback: fallback,
                ),
              ),
              const Divider(height: 1),
              BusinessDetailRow('Role', widget.roleLabel),
              const Divider(height: 1),
              BusinessDetailRow(
                'Email',
                _displayValue(
                  widget.email ?? snapshot.data?.email,
                  fallback: fallback,
                ),
              ),
              const Divider(height: 1),
              BusinessDetailRow(
                'Phone number',
                _displayValue(widget.phoneNumber),
              ),
              const Divider(height: 1),
              BusinessDetailRow(
                'Business ID',
                _displayValue(widget.businessId),
              ),
              if (snapshot.connectionState == ConnectionState.done &&
                  snapshot.hasError)
                TextButton(
                  onPressed: () => setState(() {
                    _registeredContact = widget.loadRegisteredContact!();
                  }),
                  child: const Text('Retry loading profile details'),
                ),
              const SizedBox(height: 16),
              if (widget.onSupport != null)
                OutlinedButton.icon(
                  onPressed: widget.onSupport,
                  icon: const Icon(Icons.help_outline),
                  label: const Text('Help & Support'),
                ),
              FilledButton.icon(
                onPressed: _signingOut ? null : _confirmSignOut,
                icon: const Icon(Icons.logout_rounded),
                label: Text(_signingOut ? 'Signing out…' : 'Sign out'),
              ),
            ],
          ),
        );
      },
    ),
  );

  String _displayValue(String? value, {String fallback = '—'}) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? fallback : trimmed;
  }
}
