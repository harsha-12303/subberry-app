import 'package:flutter/material.dart';

import '../../accounts.dart';
import '../design/business_registration_theme.dart';
import '../models/business_access.dart';
import 'business_module_components.dart';

class BusinessRegistrationReviewSection {
  const BusinessRegistrationReviewSection({
    required this.title,
    required this.details,
    required this.onEdit,
  });

  final String title;
  final Iterable<MapEntry<String, String>> details;
  final VoidCallback onEdit;
}

class BusinessRegistrationReview extends StatefulWidget {
  const BusinessRegistrationReview({
    super.key,
    required this.sections,
    required this.onSubmit,
    this.changedFields,
  });

  final List<BusinessRegistrationReviewSection> sections;
  final Future<BusinessWorkspaceResolution> Function() onSubmit;
  final List<String>? changedFields;

  @override
  State<BusinessRegistrationReview> createState() =>
      _BusinessRegistrationReviewState();
}

class _BusinessRegistrationReviewState
    extends State<BusinessRegistrationReview> {
  bool _submitting = false;
  String? _error;

  Future<void> _submit(BuildContext themedContext) async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      if (widget.changedFields case final fields?) {
        final confirmed = await confirmBusinessChanges(
          themedContext,
          title: 'Confirm business changes',
          consequence:
              'The Subberry team will review your changes. Your approved '
              'business profile and bank verification stay active during review.',
          changedFields: fields,
        );
        if (!mounted) return;
        if (!confirmed) {
          Navigator.of(context).pop();
          return;
        }
      }
      final result = await widget.onSubmit();
      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = accountError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = businessRegistrationTheme(Theme.of(context));
    final textTheme = theme.textTheme;
    return Theme(
      data: theme,
      child: Builder(
        builder: (context) => PopScope(
          canPop: !_submitting,
          child: Scaffold(
            appBar: AppBar(title: const Text('Review Your Details')),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final section in widget.sections)
                          Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            elevation: 0,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          section.title,
                                          style: textTheme.titleSmall,
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: _submitting
                                            ? null
                                            : section.onEdit,
                                        child: Text(
                                          'Edit',
                                          semanticsLabel:
                                              'Edit ${section.title}',
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (section.details.isEmpty)
                                    Text(
                                      'No details provided',
                                      style: textTheme.bodySmall,
                                    ),
                                  for (final detail in section.details)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            detail.key,
                                            style: textTheme.bodySmall
                                                ?.copyWith(
                                                  color: theme
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                          ),
                                          Text(
                                            detail.value,
                                            style: textTheme.bodyMedium,
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        if (_error case final error?)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                error,
                                style: TextStyle(
                                  color: theme.colorScheme.error,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 6),
                        FilledButton(
                          onPressed: _submitting
                              ? null
                              : () => _submit(context),
                          child: Text(
                            _submitting
                                ? 'Submitting…'
                                : 'Submit for verification',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
