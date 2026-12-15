import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../loading_ui.dart';
import '../design/subberry_theme.dart';
import '../services/firestore_repository.dart';
import 'business_module_components.dart';

class BusinessProfileScreen extends StatefulWidget {
  const BusinessProfileScreen({
    super.key,
    required this.businessId,
    this.initialBusiness,
    this.onEditDetails,
    required this.repository,
  });

  final String businessId;
  final FirestoreDocument? initialBusiness;
  final Future<void> Function()? onEditDetails;
  final FirestoreRepository repository;

  @override
  State<BusinessProfileScreen> createState() => _BusinessProfileScreenState();
}

class _BusinessProfileScreenState extends State<BusinessProfileScreen> {
  Map<String, dynamic> _details = const {};
  StreamSubscription<FirestoreDocument?>? _listener;
  bool _loading = true;
  bool _editing = false;
  String? _error;

  FirestoreRepository get _repository => widget.repository;

  @override
  void initState() {
    super.initState();
    _watchProfile();
  }

  @override
  void didUpdateWidget(covariant BusinessProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId ||
        oldWidget.repository != widget.repository) {
      _watchProfile();
    }
  }

  @override
  void dispose() {
    unawaited(_listener?.cancel());
    super.dispose();
  }

  void _watchProfile() {
    unawaited(_listener?.cancel());
    final id = widget.businessId;
    if (id.trim().isEmpty) {
      setState(() {
        _loading = false;
        _error = 'This account has no business workspace assigned.';
      });
      return;
    }
    setState(() {
      final initialBusiness = widget.initialBusiness;
      _details = initialBusiness?.id == id ? initialBusiness!.data : const {};
      _loading = _details.isEmpty;
      _error = null;
    });
    _listener = _repository
        .watchBusinessRecord(id)
        .listen(
          (document) {
            if (!mounted) return;
            setState(() {
              _details = document?.data ?? const {};
              _loading = false;
              _error = document == null
                  ? 'Business profile was not found.'
                  : null;
            });
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _error = 'Business profile could not be loaded.';
            });
          },
          onDone: () {
            if (!mounted || !_loading) return;
            setState(() {
              _loading = false;
              _error = 'No business profile data was returned.';
            });
          },
        );
  }

  Future<void> _editDetails() async {
    final edit = widget.onEditDetails;
    if (_editing || edit == null) return;
    setState(() => _editing = true);
    try {
      await edit();
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Business profile')),
    body: SafeArea(
      top: false,
      bottom: widget.onEditDetails == null,
      child: _buildContent(context),
    ),
    bottomNavigationBar: widget.onEditDetails == null
        ? null
        : DecoratedBox(
            decoration: SubberryStyles.bottomBar,
            child: SafeArea(
              top: false,
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: SubberryStyles.contentWidth,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _editing ? null : _editDetails,
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Edit details'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
  );

  Widget _buildContent(BuildContext context) {
    if (_loading) {
      return const BusinessPageBody(
        children: [
          SkeletonRows(
            label: 'Loading business profile',
            count: 1,
            leadingSize: 64,
          ),
          SizedBox(height: 12),
          SkeletonRows(label: 'Loading workspace details', count: 1, lines: 3),
        ],
      );
    }
    if (_error case final error?) {
      return BusinessPageBody(
        children: [
          BusinessEmptyState(
            title: 'Business profile unavailable',
            message: error,
          ),
          TextButton.icon(
            onPressed: _watchProfile,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
        ],
      );
    }

    final about = _text(_details['about']);
    final phone = _text(_details['phone']);
    final email = _text(_details['contactEmail']);
    final address = _text(_details['address']) ?? _text(_details['city']);
    final rawHours = _details['openingHours'];
    final hours = switch (rawHours) {
      Map entries => [
        for (final entry in entries.entries)
          if (_text(entry.value) case final value?)
            if (_text(entry.key) case final label?)
              (label == 'Mon – Fri' ? 'Monday to Friday' : label, value),
      ],
      List entries => [
        for (final entry in entries)
          if (_text(entry) case final value?) (null, value),
      ],
      String entry when entry.trim().isNotEmpty => [(null, entry.trim())],
      _ => const <(String?, String)>[],
    };
    final createdAt = switch (_details['createdAt']) {
      Timestamp timestamp => timestamp.toDate(),
      DateTime date => date,
      String date => DateTime.tryParse(date),
      _ => null,
    };
    final status = _text(_details['status']);
    final sections = [
      _identityCard(context),
      if (about != null) _section(context, 'About', [Text(about)]),
      if (phone != null || email != null)
        _section(context, 'Contact', [
          if (phone != null) _profileField(context, 'Phone', phone),
          if (email != null) _profileField(context, 'Email', email),
        ]),
      if (address != null) _section(context, 'Location', [Text(address)]),
      if (hours.isNotEmpty)
        _section(context, 'Opening hours', [
          for (final (label, value) in hours)
            if (label != null)
              _profileField(context, label, value)
            else
              Text(value),
        ]),
      _section(context, 'Workspace details', [
        if (status != null)
          _profileField(
            context,
            'Status',
            status[0].toUpperCase() + status.substring(1),
          ),
        if (createdAt != null)
          _profileField(context, 'Created', formatBusinessDate(createdAt)),
        _profileField(
          context,
          'Business ID',
          widget.businessId,
          selectable: true,
        ),
      ]),
    ];
    return BusinessPageBody(
      children: [
        for (final (index, section) in sections.indexed) ...[
          if (index > 0) const SizedBox(height: 12),
          section,
        ],
      ],
    );
  }

  Widget _identityCard(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final logo = Uri.tryParse(_text(_details['imageUrl']) ?? '');
    final category = _text(_details['category']);
    final published = _details['published'];
    const placeholder = Center(
      child: Icon(
        Icons.storefront_outlined,
        size: 30,
        color: SubberryColors.ink,
      ),
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: SubberryStyles.card,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: ColoredBox(
              color: SubberryColors.selection,
              child: SizedBox.square(
                dimension: 64,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child:
                      logo != null &&
                          (logo.scheme == 'https' || logo.scheme == 'http') &&
                          logo.host.isNotEmpty
                      ? Image.network(
                          logo.toString(),
                          cacheWidth:
                              (52 * MediaQuery.devicePixelRatioOf(context))
                                  .ceil(),
                          fit: BoxFit.contain,
                          frameBuilder: (_, child, frame, cached) =>
                              frame == null && !cached ? placeholder : child,
                          errorBuilder: (_, _, _) => placeholder,
                        )
                      : placeholder,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _text(_details['name']) ?? 'Business',
                  style: theme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (category != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    category,
                    style: theme.bodyMedium?.copyWith(
                      color: SubberryColors.muted,
                    ),
                  ),
                ],
                if (published is bool) ...[
                  const SizedBox(height: 8),
                  BusinessStatusBadge(
                    label: published ? 'Published' : 'Unpublished',
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String title, List<Widget> details) =>
      Container(
        padding: const EdgeInsets.all(16),
        decoration: SubberryStyles.card,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            ...details,
          ],
        ),
      );

  Widget _profileField(
    BuildContext context,
    String label,
    String value, {
    bool selectable = false,
  }) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.bodySmall?.copyWith(color: SubberryColors.muted),
        ),
        const SizedBox(height: 3),
        if (selectable)
          SelectableText(value, style: theme.bodyMedium)
        else
          Text(value, style: theme.bodyMedium),
      ],
    );
  }

  String? _text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;
}
