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
    final hasBankDetails = payment?['accountSummaryAvailable'] == true;
    final needsBankDetails =
        status == 'verified' && !hasBankDetails && onOpen != null;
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
        if (!loading &&
            status == 'verified' &&
            (needsBankDetails ||
                summaryReview == 'pending' ||
                summaryReview == 'rejected')) ...[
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

    return Material(
      type: MaterialType.transparency,
      child: Ink(
        width: double.infinity,
        decoration: SubberryStyles.card,
        child: InkWell(
          borderRadius: SubberryStyles.cardBorder,
          onTap: !loading && status == 'verified' ? onOpen : null,
          child: Padding(
            padding: const EdgeInsets.all(16),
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
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: action,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class BusinessBankDetailsScreen extends StatefulWidget {
  const BusinessBankDetailsScreen({
    super.key,
    required this.applications,
    required this.businessId,
    required this.reviewPending,
    this.readOnly = false,
  });

  final BusinessApplications applications;
  final String businessId;
  final bool reviewPending;
  final bool readOnly;

  @override
  State<BusinessBankDetailsScreen> createState() =>
      _BusinessBankDetailsScreenState();
}

class _BusinessBankDetailsScreenState extends State<BusinessBankDetailsScreen> {
  late var _account = widget.applications.loadOwnBankAccount(widget.businessId);

  Future<void> _openForm() async {
    final submitted = await Navigator.of(context).push<bool>(
      businessPageRoute<bool>(
        (_) => BusinessBankVerificationScreen(
          applications: widget.applications,
          businessId: widget.businessId,
          editing: true,
        ),
      ),
    );
    if (submitted == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: SubberryColors.canvas,
    appBar: AppBar(title: const Text('Bank details')),
    body: SafeArea(
      child: FutureBuilder<BusinessBankAccountSummary?>(
        future: _account,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text('Could not load your bank details.'),
                TextButton(
                  onPressed: () => setState(() {
                    _account = widget.applications.loadOwnBankAccount(
                      widget.businessId,
                    );
                  }),
                  child: const Text('Retry'),
                ),
              ],
            );
          }
          final account = snapshot.data;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (widget.reviewPending) ...[
                const Text('Your bank details are under review.'),
                const SizedBox(height: 16),
              ],
              if (account == null)
                const Text('There are no approved bank details on file.')
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: SubberryStyles.card,
                  child: Column(
                    children: [
                      BusinessDetailRow(
                        'Account holder',
                        _display(account.accountHolderName),
                      ),
                      const Divider(height: 1),
                      BusinessDetailRow(
                        'Bank name',
                        _display(account.bankName),
                      ),
                      const Divider(height: 1),
                      BusinessDetailRow(
                        'Account number',
                        account.accountNumberLast4.isEmpty
                            ? 'Not provided'
                            : '•••• ${account.accountNumberLast4}',
                      ),
                      const Divider(height: 1),
                      BusinessDetailRow('IFSC code', _display(account.ifsc)),
                      const Divider(height: 1),
                      BusinessDetailRow('UPI ID', _display(account.upiId)),
                    ],
                  ),
                ),
              if (!widget.reviewPending && !widget.readOnly) ...[
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _openForm,
                  child: Text(
                    account == null
                        ? 'Submit bank details'
                        : 'Edit bank details',
                  ),
                ),
              ],
            ],
          );
        },
      ),
    ),
  );

  String _display(String value) =>
      value.trim().isEmpty ? 'Not provided' : value.trim();
}

class BusinessBankVerificationScreen extends StatefulWidget {
  const BusinessBankVerificationScreen({
    super.key,
    required this.applications,
    required this.businessId,
    this.editing = false,
  });

  final BusinessApplications applications;
  final String businessId;
  final bool editing;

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
  bool _loadingDetails = false;
  String? _loadError;
  BusinessBankAccountSummary? _savedAccount;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.editing) _loadDetails();
  }

  Future<void> _loadDetails() async {
    setState(() {
      _loadingDetails = true;
      _loadError = null;
    });
    try {
      final account = await widget.applications.loadOwnBankAccount(
        widget.businessId,
      );
      if (!mounted) return;
      setState(() {
        _name.text = account?.accountHolderName ?? '';
        _bankName.text = account?.bankName ?? '';
        _ifsc.text = account?.ifsc ?? '';
        _upiId.text = account?.upiId ?? '';
        _savedAccount = account;
        _loadingDetails = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingDetails = false;
        _loadError = accountError(error);
      });
    }
  }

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
    final name = _name.text.trim();
    final bankName = _bankName.text.trim();
    final accountNumber = _account.text.trim();
    final confirmation = _confirmation.text.trim();
    final ifsc = _ifsc.text.trim().toUpperCase();
    final upiId = _upiId.text.trim();
    final saved = _savedAccount;
    final changedFields = [
      if (name != (saved?.accountHolderName.trim() ?? '')) 'Account holder',
      if (bankName != (saved?.bankName.trim() ?? '')) 'Bank name',
      if (accountNumber.isNotEmpty)
        'Account number (ends in ${accountNumber.substring(accountNumber.length - 4)})',
      if (ifsc != (saved?.ifsc.trim().toUpperCase() ?? '')) 'IFSC code',
      if (upiId != (saved?.upiId.trim() ?? '')) 'UPI ID',
    ];
    if (widget.editing && changedFields.isEmpty) {
      setState(() => _error = 'Change a bank detail before submitting.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.editing) {
        final confirmed = await confirmBusinessChanges(
          context,
          title: 'Confirm bank changes',
          consequence:
              'A Super Admin must approve the updated bank details '
              'before they take effect. Your current bank verification stays active during review.',
          changedFields: changedFields,
        );
        if (!mounted || !confirmed) return;
      }
      await widget.applications.verifyBankAccount(
        businessId: widget.businessId,
        accountHolderName: name,
        bankName: bankName,
        accountNumber: accountNumber,
        confirmAccountNumber: confirmation,
        ifsc: ifsc,
        upiId: upiId,
      );
      if (mounted) Navigator.pop(context, true);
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
    appBar: AppBar(
      title: Text(
        widget.editing ? 'Edit bank details' : 'Bank Account Verification',
      ),
    ),
    body: SafeArea(child: _buildBody()),
  );

  Widget _buildBody() {
    if (_loadingDetails) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError case final message?) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(message),
          TextButton(onPressed: _loadDetails, child: const Text('Retry')),
        ],
      );
    }
    final accountNumberLast4 = _savedAccount?.accountNumberLast4 ?? '';
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            widget.editing
                ? 'New bank details take effect after Super Admin approval.'
                : 'Submit your bank details for Super Admin review.',
          ),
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
          if (accountNumberLast4.isNotEmpty)
            Text(
              'Current account ends in $accountNumberLast4. '
              'Enter a new account number to replace it.',
            ),
          _field(_account, 'Account Number (optional)', (value) {
            final number = value?.trim() ?? '';
            return number.isEmpty || RegExp(r'^\d{5,35}$').hasMatch(number)
                ? null
                : 'Enter a valid bank account number.';
          }, accountNumber: true),
          _field(_confirmation, 'Confirm Account Number (optional)', (value) {
            final confirmation = value?.trim() ?? '';
            return confirmation.isEmpty || confirmation == _account.text.trim()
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
            Text(_error!, style: const TextStyle(color: SubberryColors.error)),
            const SizedBox(height: 12),
          ],
          FilledButton(
            onPressed: _busy ? null : _verify,
            child: Text(
              _busy
                  ? 'Submitting bank details'
                  : widget.editing
                  ? 'Submit changes for verification'
                  : 'Submit bank details',
            ),
          ),
        ],
      ),
    );
  }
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
