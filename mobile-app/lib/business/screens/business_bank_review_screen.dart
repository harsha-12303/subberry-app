import 'package:flutter/material.dart';

import '../../loading_ui.dart';
import '../../accounts.dart';
import '../design/subberry_theme.dart';
import '../services/business_applications.dart';

class BusinessBankReviewScreen extends StatefulWidget {
  const BusinessBankReviewScreen({super.key, required this.applications});

  final BusinessApplications applications;

  @override
  State<BusinessBankReviewScreen> createState() =>
      _BusinessBankReviewScreenState();
}

class _BusinessBankReviewScreenState extends State<BusinessBankReviewScreen> {
  late Future<List<BusinessBankReview>> _queue = widget.applications
      .listBankReviews();
  bool _reviewing = false;

  void _reload() {
    final queue = widget.applications.listBankReviews();
    setState(() {
      _queue = queue;
    });
  }

  Future<void> _openReview(BusinessBankReview review) async {
    if (_reviewing) return;
    setState(() => _reviewing = true);
    try {
      final account = await widget.applications.loadBankReview(review);
      if (!mounted) return;
      final decision = await showDialog<({String status, String remarks})>(
        context: context,
        builder: (_) => _BankReviewDialog(
          businessName: review.businessName,
          account: account,
        ),
      );
      if (decision == null || !mounted) return;
      await widget.applications.reviewBankAccount(
        review,
        decision: decision.status,
        remarks: decision.remarks,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              decision.status == 'approved'
                  ? 'Bank account approved.'
                  : 'Bank account rejected.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(accountError(error))));
      }
    } finally {
      if (mounted) {
        _reviewing = false;
        _reload();
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: SubberryColors.canvas,
    appBar: AppBar(
      title: const Text('Bank account reviews'),
      actions: [
        IconButton(
          tooltip: 'Refresh bank accounts',
          onPressed: _reviewing ? null : _reload,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: FutureBuilder<List<BusinessBankReview>>(
        future: _queue,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: SkeletonRows(
                label: 'Loading bank reviews',
                leadingSize: 24,
                lines: 1,
              ),
            );
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(accountError(snapshot.error!)),
              ),
            );
          }
          final requests = snapshot.data ?? const [];
          if (requests.isEmpty) {
            return const Center(
              child: Text('No bank accounts awaiting review.'),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: requests.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final request = requests[index];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.account_balance_outlined),
                  title: Text(request.businessName),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _reviewing ? null : () => _openReview(request),
                ),
              );
            },
          );
        },
      ),
    ),
  );
}

class _BankReviewDialog extends StatefulWidget {
  const _BankReviewDialog({required this.businessName, required this.account});

  final String businessName;
  final BusinessBankAccount account;

  @override
  State<_BankReviewDialog> createState() => _BankReviewDialogState();
}

class _BankReviewDialogState extends State<_BankReviewDialog> {
  String _remarks = '';

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    final details = {
      'Account holder': account.accountHolderName,
      'Bank name': account.bankName,
      'Account number': account.accountNumber,
      'IFSC': account.ifsc,
      'UPI ID': account.upiId ?? '',
    };
    return AlertDialog(
      title: Text(widget.businessName),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final detail in details.entries)
              if (detail.value.isNotEmpty) ...[
                Text(detail.key),
                SelectableText(detail.value),
                const SizedBox(height: 8),
              ],
            TextField(
              maxLines: 2,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: 'Reason if rejecting',
                helperText: 'Shown to the business owner',
              ),
              onChanged: (value) => setState(() => _remarks = value.trim()),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        OutlinedButton(
          onPressed: _remarks.isEmpty
              ? null
              : () => Navigator.pop(context, (
                  status: 'rejected',
                  remarks: _remarks,
                )),
          child: const Text('Reject'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, (status: 'approved', remarks: '')),
          child: const Text('Approve'),
        ),
      ],
    );
  }
}
