import 'dart:async';

import 'package:flutter/material.dart';

import '../../loading_ui.dart';
import '../../accounts.dart';
import '../design/subberry_theme.dart';
import '../models/business_application.dart';
import '../models/business_kyc.dart';

typedef BusinessApplicationsLoader =
    Future<List<BusinessApplication>> Function();
typedef BusinessApplicationReviewer = Future<void> Function(
  BusinessApplication application,
  String decision,
  String? reason,
);
typedef BusinessKycDocumentOpener = Future<void> Function(
  String businessId,
  BusinessKycKind kind, {
  String? profileEditRevision,
});

const _reviewKycLabels = {
  'username': 'KYC username',
  'email': 'KYC email',
  'mobile': 'KYC mobile',
  'line1': 'KYC address line 1',
  'line2': 'KYC address line 2',
  'city': 'KYC city',
  'state': 'KYC state',
  'pincode': 'KYC PIN code',
  'bankName': 'Bank name',
  'accountNumber': 'Bank account number',
  'ifsc': 'IFSC',
  'merchantId': 'Merchant ID',
  'upiId': 'UPI ID',
};

class BusinessVerificationAdminScreen extends StatefulWidget {
  const BusinessVerificationAdminScreen({
    super.key,
    required this.loadApplications,
    this.watchQueue,
    this.watchProfileEdits,
    this.onBankReviews,
    this.onSupportInbox,
    required this.reviewApplication,
    required this.openDocument,
    required this.onSignOut,
  });

  final BusinessApplicationsLoader loadApplications;
  final Stream<void>? watchQueue;
  final Stream<void>? watchProfileEdits;
  final VoidCallback? onBankReviews;
  final VoidCallback? onSupportInbox;
  final BusinessApplicationReviewer reviewApplication;
  final BusinessKycDocumentOpener openDocument;
  final VoidCallback onSignOut;

  @override
  State<BusinessVerificationAdminScreen> createState() =>
      _BusinessVerificationAdminScreenState();
}

class _BusinessVerificationAdminScreenState
    extends State<BusinessVerificationAdminScreen> {
  List<BusinessApplication> _applications = const [];
  String? _error;
  String? _workingBusinessId;
  String? _openingDocument;
  bool _loading = true;
  bool _reloadPending = false;
  StreamSubscription<void>? _queueUpdates;
  StreamSubscription<void>? _profileEditUpdates;

  @override
  void initState() {
    super.initState();
    unawaited(_loadApplications());
    _queueUpdates = widget.watchQueue?.listen(
      _queueChanged,
      onError: (Object error) {},
    );
    _profileEditUpdates = widget.watchProfileEdits?.listen(
      _queueChanged,
      onError: (Object error) {},
    );
  }

  void _queueChanged(void _) {
    if (_loading) {
      _reloadPending = true;
    } else {
      unawaited(_loadApplications());
    }
  }

  @override
  void dispose() {
    unawaited(_queueUpdates?.cancel());
    unawaited(_profileEditUpdates?.cancel());
    super.dispose();
  }

  Future<void> _loadApplications() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final applications = await widget.loadApplications();
      if (!mounted) return;
      setState(() {
        _applications = applications;
        _loading = false;
      });
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business application review',
        ),
      );
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    } finally {
      if (mounted && _reloadPending) {
        _reloadPending = false;
        unawaited(_loadApplications());
      }
    }
  }

  Future<String?> _reviewRemarks(
    BusinessApplication application,
    String decision,
  ) {
    var remarks = '';
    final approved = decision == 'approved';
    final title = switch (decision) {
      'approved' =>
        application.isProfileEdit
            ? 'Approve these business changes?'
            : 'Approve this business?',
      'rejected' =>
        application.isProfileEdit
            ? 'Reject this edit request?'
            : 'Reject this application?',
      _ => 'Request corrections?',
    };
    final action = switch (decision) {
      'approved' => 'Approve',
      'rejected' => 'Reject',
      _ => 'Request corrections',
    };
    return showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(application.name),
                const SizedBox(height: 12),
                TextField(
                  autofocus: !approved,
                  maxLines: 3,
                  maxLength: 1000,
                  decoration: InputDecoration(
                    labelText: approved ? 'Remarks (optional)' : 'Remarks',
                    hintText:
                        'These remarks are shared with the business owner.',
                  ),
                  onChanged: (value) =>
                      setDialogState(() => remarks = value.trim()),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: approved || remarks.isNotEmpty
                  ? () => Navigator.pop(context, remarks)
                  : null,
              child: Text(action),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _review(BusinessApplication application, String decision) async {
    final reason = await _reviewRemarks(application, decision);
    if (!mounted || reason == null || _workingBusinessId != null) return;
    setState(() {
      _workingBusinessId = application.businessId;
      _error = null;
    });
    try {
      await widget.reviewApplication(application, decision, reason);
      if (!mounted) return;
      setState(() {
        _applications = _applications
            .where((item) => item.businessId != application.businessId)
            .toList();
        _workingBusinessId = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(switch (decision) {
            'approved' =>
              application.isProfileEdit
                  ? 'Business changes approved for ${application.name}.'
                  : '${application.name} approved.',
            'rejected' =>
              application.isProfileEdit
                  ? 'Edit request rejected for ${application.name}.'
                  : '${application.name} rejected.',
            _ => 'Corrections requested for ${application.name}.',
          }),
        ),
      );
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business application review',
        ),
      );
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _workingBusinessId = null;
      });
    }
  }

  Future<void> _openDocument(
    BusinessApplication application,
    BusinessKycKind kind,
  ) async {
    if (_openingDocument != null) return;
    setState(() => _openingDocument = '${application.businessId}:${kind.key}');
    try {
      await widget.openDocument(
        application.businessId,
        kind,
        profileEditRevision: application.profileEditRevision,
      );
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is AccountException
                  ? error.message
                  : 'Could not open this document. Please try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _openingDocument = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SubberryColors.canvas,
      appBar: AppBar(
        title: const Text('Business verification'),
        bottom: widget.onBankReviews == null
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(48),
                child: TextButton.icon(
                  icon: const Icon(Icons.account_balance_outlined),
                  onPressed: widget.onBankReviews,
                  label: const Text('Bank account reviews'),
                ),
              ),
        actions: [
          if (widget.onSupportInbox != null)
            IconButton(
              tooltip: 'Support Inbox',
              color: SubberryColors.ink,
              onPressed: widget.onSupportInbox,
              icon: const Icon(Icons.support_agent_outlined),
            ),
          IconButton(
            tooltip: 'Refresh applications',
            onPressed: _loading ? null : _loadApplications,
            icon: const Icon(Icons.refresh_rounded),
          ),
          TextButton(
            onPressed: widget.onSignOut,
            child: const Text('Sign out'),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadApplications,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'Business requests awaiting review',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              const Text(
                'Review new registrations and changes to approved business profiles.',
                style: TextStyle(color: SubberryColors.muted, fontSize: 13),
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                _errorPanel(),
              ],
              if (_loading && _applications.isEmpty) ...[
                const SizedBox(height: 12),
                const SkeletonRows(
                  label: 'Loading business applications',
                  lines: 4,
                ),
              ],
              if (!_loading && _applications.isEmpty) ...[
                const SizedBox(height: 28),
                const Text(
                  'There are no business applications awaiting review.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: SubberryColors.muted),
                ),
              ],
              for (final application in _applications)
                _applicationCard(application),
            ],
          ),
        ),
      ),
    );
  }

  Widget _errorPanel() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: SubberryColors.surface,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_error!, style: const TextStyle(color: SubberryColors.ink)),
        TextButton(
          onPressed: _loading ? null : _loadApplications,
          child: const Text('Retry'),
        ),
      ],
    ),
  );

  Widget _applicationCard(BusinessApplication application) {
    final isWorking = _workingBusinessId == application.businessId;
    final actionsEnabled = _workingBusinessId == null;
    return Card(
      margin: const EdgeInsets.only(top: 18),
      color: SubberryColors.paper,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _BusinessLogo(imageUrl: application.imageUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    application.name,
                    style: const TextStyle(
                      color: SubberryColors.ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            _detail('Business ID', application.businessId),
            Text(
              application.category,
              style: const TextStyle(
                color: SubberryColors.action,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (application.about.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(application.about),
            ],
            const SizedBox(height: 10),
            _detail(
              'Request type',
              application.isProfileEdit
                  ? 'Business edit request'
                  : 'New registration',
            ),
            _detail('Owner', application.ownerName),
            _detail('Business email', application.contactEmail),
            _detail('Owner account email', application.ownerEmail),
            _detail('Phone', application.phone),
            _detail('Operating address', application.address),
            _detail('Registered address', application.registeredAddress),
            _detail('GSTIN', application.gstin),
            _detail('PAN', application.pan),
            if (application.kycDetails.values.any(
              (value) => value.trim().isNotEmpty,
            )) ...[
              const SizedBox(height: 12),
              const Text(
                'KYC and bank details',
                style: TextStyle(
                  color: SubberryColors.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
              for (final entry in _reviewKycLabels.entries)
                _detail(entry.value, application.kycDetails[entry.key] ?? ''),
            ],
            if (application.kycDocuments.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                'Uploaded documents',
                style: TextStyle(
                  color: SubberryColors.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
              for (final kind in application.kycDocuments)
                Row(
                  children: [
                    Expanded(child: Text(kind.label)),
                    IconButton(
                      key: ValueKey(
                        'view-kyc-${application.businessId}-${kind.key}',
                      ),
                      tooltip: 'View ${kind.label}',
                      onPressed: _openingDocument == null
                          ? () => _openDocument(application, kind)
                          : null,
                      icon: const Icon(Icons.visibility_outlined),
                    ),
                  ],
                ),
            ],
            if (application.createdAt case final createdAt?) ...[
              _detail('Submitted', _formatDate(createdAt)),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: isWorking
                      ? null
                      : actionsEnabled
                      ? () => _review(application, 'approved')
                      : null,
                  child: isWorking
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          application.isProfileEdit
                              ? 'Approve changes'
                              : 'Approve',
                        ),
                ),
                OutlinedButton(
                  onPressed: actionsEnabled
                      ? () => _review(application, 'corrections_requested')
                      : null,
                  child: const Text('Request corrections'),
                ),
                OutlinedButton(
                  onPressed: isWorking
                      ? null
                      : actionsEnabled
                      ? () => _review(application, 'rejected')
                      : null,
                  child: const Text('Reject'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _detail(String label, String value) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        '$label: $value',
        style: const TextStyle(color: SubberryColors.muted, fontSize: 12),
      ),
    );
  }

  String _formatDate(DateTime value) {
    final date = value.toLocal();
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }
}

class _BusinessLogo extends StatelessWidget {
  const _BusinessLogo({required this.imageUrl});

  final String imageUrl;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: SizedBox(
      width: 48,
      height: 48,
      child: imageUrl.trim().isEmpty
          ? const ColoredBox(
              color: SubberryColors.surface,
              child: Icon(
                Icons.storefront_outlined,
                color: SubberryColors.action,
              ),
            )
          : Image.network(
              imageUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const ColoredBox(
                color: SubberryColors.surface,
                child: Icon(
                  Icons.storefront_outlined,
                  color: SubberryColors.action,
                ),
              ),
            ),
    ),
  );
}
