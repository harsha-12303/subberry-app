import 'package:flutter/material.dart';

import '../../loading_ui.dart';
import '../../accounts.dart';
import '../design/subberry_theme.dart';
import '../services/business_applications.dart';
import '../services/firestore_repository.dart';
import 'business_module_components.dart';

class BusinessPaymentVerificationCard extends StatelessWidget {
  const BusinessPaymentVerificationCard({
    super.key,
    required this.payment,
    required this.loading,
    this.onOpen,
    this.onRefresh,
    this.checking = false,
  });

  final Map<String, dynamic>? payment;
  final bool loading;
  final VoidCallback? onOpen;
  final VoidCallback? onRefresh;
  final bool checking;

  @override
  Widget build(BuildContext context) {
    final status = payment?['status'];
    final message = payment?['message'];
    final summaryReview = payment?['summaryReviewStatus'];
    final needsBankDetails =
        !loading &&
        status == 'verified' &&
        payment?['accountSummaryAvailable'] != true &&
        onOpen != null;
    final description = loading
        ? 'Checking bank verification…'
        : switch (status) {
            'verified' => 'Bank account verified',
            'pending' => 'Pending bank verification',
            'rejected' => 'Bank verification rejected',
            'unavailable' => 'Bank verification is unavailable',
            _ => 'Required to publish membership',
          };
    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Bank account', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 3),
        Text(description, style: const TextStyle(color: SubberryColors.muted)),
        if (message is String && message.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(message, style: const TextStyle(color: SubberryColors.muted)),
        ],
        if (needsBankDetails) ...[
          const SizedBox(height: 4),
          Text(switch (summaryReview) {
            'pending' => 'Your bank details are under review.',
            'rejected' =>
              (payment?['summaryReviewMessage'] as String?) ??
                  'Please submit your bank details again.',
            _ =>
              'Submit your bank details to complete the verification record.',
          }),
        ],
      ],
    );
    final Widget? action = switch ((loading, status)) {
      (true, _) => null,
      (_, 'verified') when needsBankDetails && summaryReview != 'pending' =>
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const BusinessStatusBadge(label: 'Verified'),
            const SizedBox(height: 6),
            OutlinedButton(
              onPressed: onOpen,
              child: const Text(
                'Submit bank details',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      (_, 'verified') => const BusinessStatusBadge(label: 'Verified'),
      (_, 'pending') when onRefresh != null => OutlinedButton(
        onPressed: checking ? null : onRefresh,
        child: Text(
          checking ? 'Checking…' : 'Check status',
          textAlign: TextAlign.center,
        ),
      ),
      (_, 'pending') => const BusinessStatusBadge(label: 'Pending'),
      (_, _) when onOpen != null => FilledButton(
        onPressed: onOpen,
        child: Text(
          status == 'rejected'
              ? 'Resubmit bank details'
              : 'Verify bank account',
          textAlign: TextAlign.center,
        ),
      ),
      (_, 'rejected') => const BusinessStatusBadge(label: 'Rejected'),
      _ => null,
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: SubberryStyles.card,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (action == null) return summary;
          final minRowWidth = MediaQuery.textScalerOf(context).scale(240);
          if (constraints.maxWidth < minRowWidth) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [summary, const SizedBox(height: 10), action],
            );
          }
          return Row(
            children: [
              Expanded(child: summary),
              const SizedBox(width: 10),
              Flexible(
                child: Align(alignment: Alignment.centerRight, child: action),
              ),
            ],
          );
        },
      ),
    );
  }
}

class BusinessBankVerificationScreen extends StatefulWidget {
  const BusinessBankVerificationScreen({
    super.key,
    required this.applications,
    required this.businessId,
  });

  final BusinessApplications applications;
  final String businessId;

  @override
  State<BusinessBankVerificationScreen> createState() =>
      _BusinessBankVerificationScreenState();
}

class _BusinessBankVerificationScreenState
    extends State<BusinessBankVerificationScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _bankName = TextEditingController();
  final _account = TextEditingController();
  final _confirmation = TextEditingController();
  final _ifsc = TextEditingController();
  final _upiId = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _bankName.dispose();
    _account.dispose();
    _confirmation.dispose();
    _ifsc.dispose();
    _upiId.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.applications.verifyBankAccount(
        businessId: widget.businessId,
        accountHolderName: _name.text.trim(),
        bankName: _bankName.text.trim(),
        accountNumber: _account.text.trim(),
        confirmAccountNumber: _confirmation.text.trim(),
        ifsc: _ifsc.text.trim().toUpperCase(),
        upiId: _upiId.text.trim(),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _error = accountError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label,
    String? Function(String?) validator, {
    bool accountNumber = false,
    TextCapitalization capitalization = TextCapitalization.none,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      enabled: !_busy,
      keyboardType: accountNumber ? TextInputType.number : TextInputType.text,
      textCapitalization: capitalization,
      obscureText: accountNumber,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(labelText: label),
      validator: validator,
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: SubberryColors.canvas,
    appBar: AppBar(title: const Text('Bank Account Verification')),
    body: SafeArea(
      child: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text('Submit your bank details for Super Admin review.'),
            const SizedBox(height: 16),
            _field(_name, 'Account Holder Name (optional)', (value) {
              final name = value?.trim() ?? '';
              return name.length > 100
                  ? 'Enter an account holder name up to 100 characters.'
                  : null;
            }, capitalization: TextCapitalization.words),
            _field(_bankName, 'Bank Name (optional)', (value) {
              final name = value?.trim() ?? '';
              return name.length > 100
                  ? 'Enter a bank name up to 100 characters.'
                  : null;
            }, capitalization: TextCapitalization.words),
            _field(_account, 'Account Number (optional)', (value) {
              final number = value?.trim() ?? '';
              return number.isEmpty || RegExp(r'^\d{5,35}$').hasMatch(number)
                  ? null
                  : 'Enter a valid bank account number.';
            }, accountNumber: true),
            _field(_confirmation, 'Confirm Account Number (optional)', (value) {
              final confirmation = value?.trim() ?? '';
              return confirmation.isEmpty ||
                      confirmation == _account.text.trim()
                  ? null
                  : 'The account numbers do not match.';
            }, accountNumber: true),
            _field(_ifsc, 'IFSC Code (optional)', (value) {
              final ifsc = (value ?? '').trim().toUpperCase();
              return ifsc.isEmpty ||
                      RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$').hasMatch(ifsc)
                  ? null
                  : 'Enter a valid 11-character IFSC code.';
            }, capitalization: TextCapitalization.characters),
            _field(_upiId, 'UPI ID', (value) {
              final upiId = value?.trim() ?? '';
              if (upiId.isEmpty) return 'Enter your UPI ID.';
              return RegExp(
                    r'^[a-z0-9._-]+@[a-z0-9.-]+$',
                    caseSensitive: false,
                  ).hasMatch(upiId)
                  ? null
                  : 'Enter a valid UPI ID.';
            }),
            if (_error != null) ...[
              Text(
                _error!,
                style: const TextStyle(color: SubberryColors.error),
              ),
              const SizedBox(height: 12),
            ],
            FilledButton(
              onPressed: _busy ? null : _verify,
              child: Text(
                _busy ? 'Submitting bank details' : 'Submit bank details',
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class BusinessVerificationNoticesScreen extends StatelessWidget {
  const BusinessVerificationNoticesScreen({
    super.key,
    required this.businessId,
    required this.repository,
  });

  final String businessId;
  final FirestoreRepository repository;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Verification notifications')),
    body: StreamBuilder<List<FirestoreDocument>>(
      stream: repository.watchVerificationNotices(businessId),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(
            child: Text('Could not load verification notifications.'),
          );
        }
        final notices = snapshot.data;
        if (notices == null) {
          return const SingleChildScrollView(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: SkeletonRows(
              label: 'Loading verification notifications',
              leadingSize: 24,
              card: false,
            ),
          );
        }
        if (notices.isEmpty) {
          return const Center(
            child: Text('No verification notifications yet.'),
          );
        }
        return ListView.builder(
          itemCount: notices.length,
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemBuilder: (context, index) {
            final notice = notices[index];
            final remarks = notice.data['remarks'] as String? ?? '';
            final unread = notice.data['read'] != true;
            return ListTile(
              leading: Icon(
                unread
                    ? Icons.notifications_active_outlined
                    : Icons.notifications_none,
              ),
              title: Text(notice.data['title'] as String),
              subtitle: remarks.isEmpty ? null : Text(remarks),
              onTap: unread
                  ? () async {
                      try {
                        await repository.markVerificationNoticeRead(
                          businessId,
                          notice.id,
                        );
                      } catch (error) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(accountError(error))),
                          );
                        }
                      }
                    }
                  : null,
            );
          },
        );
      },
    ),
  );
}
