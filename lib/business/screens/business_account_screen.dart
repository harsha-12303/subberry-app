import 'package:flutter/material.dart';

import 'business_module_components.dart';

class BusinessAccountScreen extends StatefulWidget {
  const BusinessAccountScreen({
    super.key,
    required this.roleLabel,
    required this.onSignOut,
    this.name,
    this.email,
    this.phoneNumber,
    this.businessId,
  });

  final String roleLabel;
  final Future<void> Function() onSignOut;
  final String? name;
  final String? email;
  final String? phoneNumber;
  final String? businessId;

  @override
  State<BusinessAccountScreen> createState() => _BusinessAccountScreenState();
}

class _BusinessAccountScreenState extends State<BusinessAccountScreen> {
  bool _signingOut = false;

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
    child: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BusinessDetailRow('Name', _displayValue(widget.name)),
          const Divider(height: 1),
          BusinessDetailRow('Role', widget.roleLabel),
          const Divider(height: 1),
          BusinessDetailRow('Email', _displayValue(widget.email)),
          const Divider(height: 1),
          BusinessDetailRow('Phone number', _displayValue(widget.phoneNumber)),
          const Divider(height: 1),
          BusinessDetailRow('Business ID', _displayValue(widget.businessId)),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _signingOut ? null : _confirmSignOut,
            icon: const Icon(Icons.logout_rounded),
            label: Text(_signingOut ? 'Signing out…' : 'Sign out'),
          ),
        ],
      ),
    ),
  );

  String _displayValue(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? '—' : trimmed;
  }
}
