import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:razorpay_flutter_customui/razorpay_flutter_customui.dart';

import '../../loading_ui.dart';
import '../../accounts.dart';
import '../customer_view_model.dart';
import '../models/customer_business.dart';
import '../models/customer_discount_progress.dart';
import '../models/customer_membership.dart';
import 'customer_components.dart';
import 'customer_membership_screens.dart';
import 'customer_profile_editor.dart';

enum _PaymentMethod {
  upi('UPI', Icons.account_balance_wallet_outlined),
  card('Credit or debit card', Icons.credit_card_outlined),
  netbanking('Net banking', Icons.account_balance_outlined);

  const _PaymentMethod(this.label, this.icon);
  final String label;
  final IconData icon;
}

class CustomerMembershipCheckoutScreen extends StatefulWidget {
  const CustomerMembershipCheckoutScreen({
    super.key,
    required this.model,
    required CustomerBusiness this.business,
    required this.plan,
    required this.onTab,
  }) : billMembership = null,
       quote = null,
       prepareBill = null,
       billEntry = null,
       onBillDone = null;

  CustomerMembershipCheckoutScreen.bill({
    super.key,
    required this.model,
    required CustomerMembership membership,
    required this.quote,
    required Future<MembershipCheckout> Function(CustomerBillQuote)
    this.prepareBill,
    required Widget Function(BuildContext, CustomerBillQuote?, bool, bool)
    this.billEntry,
    required Future<void> Function() this.onBillDone,
  }) : business = null,
       billMembership = membership,
       plan = membership.plan,
       onTab = null;

  final CustomerViewModel model;
  final CustomerBusiness? business;
  final CustomerMembership? billMembership;
  final CustomerBillQuote? quote;
  final Future<MembershipCheckout> Function(CustomerBillQuote)? prepareBill;
  final Widget Function(BuildContext, CustomerBillQuote?, bool, bool)?
  billEntry;
  final Future<void> Function()? onBillDone;
  final CustomerPlan plan;
  final ValueChanged<int>? onTab;

  @override
  State<CustomerMembershipCheckoutScreen> createState() =>
      _CustomerMembershipCheckoutScreenState();
}

class _CustomerMembershipCheckoutScreenState
    extends State<CustomerMembershipCheckoutScreen> {
  // The Flutter Custom SDK exposes this channel on Android and iOS. Using the
  // submit response directly keeps each callback tied to its checkout attempt.
  static const _sdk = MethodChannel('razorpay_flutter_customui');
  static const _upiHandoff = MethodChannel('subberry/upi');
  final _form = GlobalKey<FormState>();
  final _paymentFields = GlobalKey();
  final _checkoutNotice = GlobalKey();
  final _scroll = ScrollController();
  final _cardName = TextEditingController();
  final _cardNumber = TextEditingController();
  final _cardExpiry = TextEditingController();
  final _cardCvv = TextEditingController();
  MembershipCheckout? _checkout;
  Future<CustomerMembership?>? _verifiedBillMembership;
  _PaymentMethod _method = _PaymentMethod.upi;
  bool _methodOpen = false;
  Map<String, String> _banks = {};
  Map<String, String>? _upiApps;
  Map<String, Uint8List> _upiIcons = {};
  String? _upiApp;
  String? _bank;
  String? _error;
  bool _busy = false;
  bool _preparingMembership = false;
  bool get _choosingDuringPreparation =>
      _preparingMembership && _checkout == null;
  bool get _paymentInProgress => _busy && !_choosingDuringPreparation;
  bool _loadingBanks = false;
  bool _loadingUpiApps = false;
  bool get _loadingMethod => switch (_method) {
    _PaymentMethod.upi => _loadingUpiApps,
    _PaymentMethod.netbanking => _loadingBanks,
    _PaymentMethod.card => false,
  };
  bool _needsStatusCheck = false;

  bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    if (_supported && widget.billMembership == null) unawaited(_prepare());
  }

  @override
  void didUpdateWidget(covariant CustomerMembershipCheckoutScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.billMembership != null &&
        oldWidget.quote?.amountPaise != widget.quote?.amountPaise) {
      _checkout = null;
      _error = null;
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _cardName.dispose();
    _cardNumber.dispose();
    _cardExpiry.dispose();
    _cardCvv.dispose();
    super.dispose();
  }

  Future<void> _run(
    Future<void> Function() action, {
    bool preparingMembership = false,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _preparingMembership = preparingMembership;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(() => _error = customerPaymentError(error));
        unawaited(_reveal(_checkoutNotice));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _preparingMembership = false;
        });
      }
    }
  }

  Future<void> _reveal(GlobalKey key, {bool nearEnd = false}) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !_scroll.hasClients) return;
    const duration = Duration(milliseconds: 220);
    final target = key.currentContext;
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(target, alignment: .2, duration: duration);
    } else {
      await _scroll.animateTo(
        nearEnd ? _scroll.position.maxScrollExtent : 0,
        duration: duration,
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _prepare() => _run(() async {
    final repository = widget.model.repository;
    final prepareBill = widget.prepareBill;
    final checkout = prepareBill == null
        ? await repository.prepareCheckout(widget.business!.id, widget.plan.id)
        : await prepareBill(widget.quote!);
    await _showCheckout(checkout);
    if (mounted &&
        _preparingMembership &&
        _methodOpen &&
        _method == _PaymentMethod.netbanking &&
        _canPay(checkout)) {
      unawaited(_loadBanks());
    }
  }, preparingMembership: widget.billMembership == null && _checkout == null);

  Future<void> _showCheckout(MembershipCheckout checkout) async {
    if (!mounted) return;
    final isNewReceipt =
        widget.billMembership != null &&
        checkout.status == MembershipCheckoutStatus.succeeded &&
        _checkout?.status != MembershipCheckoutStatus.succeeded;
    setState(() {
      _checkout = checkout;
      _needsStatusCheck = false;
      if (isNewReceipt &&
          checkout.rewardProgress?.unlockedDiscount == false &&
          checkout.membershipId.isNotEmpty) {
        _verifiedBillMembership = widget.model
            .loadMembership(checkout.membershipId)
            .then<CustomerMembership?>(
              (record) => record,
              onError: (Object _) => null,
            );
      }
    });
    if (isNewReceipt) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
      });
    }
    if (checkout.status != MembershipCheckoutStatus.succeeded) return;
    if (widget.billMembership != null) return;
    if (checkout.membershipId.isEmpty) return;
    final membership = await widget.model.loadMembership(checkout.membershipId);
    if (!mounted) return;
    if (checkout.orderId.isEmpty) {
      Navigator.pop(context);
      return;
    }
    unawaited(
      Navigator.pushReplacement(
        context,
        customerRoute(
          context,
          CustomerSubscriptionSuccess(
            membership: membership,
            onTab: widget.onTab!,
          ),
        ),
      ),
    );
  }

  Future<void> _loadBanks() async {
    final checkout = _checkout;
    if (checkout == null || _loadingBanks || _banks.isNotEmpty) return;
    setState(() {
      _loadingBanks = true;
      _error = null;
    });
    try {
      // The SDK processes initialization on the platform channel before the
      // next call. Some plugin versions do not reply to initialization.
      unawaited(
        _sdk
            .invokeMethod<void>('initilizeSDK', checkout.keyId)
            .then<void>((_) {}, onError: (Object _) {}),
      );
      final methods = await Razorpay().getPaymentMethods().timeout(
        const Duration(seconds: 12),
      );
      final netbanking = methods['netbanking'];
      if (!mounted) return;
      if (netbanking is! Map || netbanking.isEmpty) {
        throw const AccountException('Net banking is unavailable.');
      }
      final entries =
          netbanking.entries
              .where((entry) => entry.key is String && entry.value is String)
              .map(
                (entry) => MapEntry(entry.key as String, entry.value as String),
              )
              .toList()
            ..sort((a, b) => a.value.compareTo(b.value));
      setState(() => _banks = Map.fromEntries(entries));
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not load the banks. Try again.');
      }
    } finally {
      if (mounted) setState(() => _loadingBanks = false);
    }
  }

  void _selectMethod(_PaymentMethod method) {
    if (_paymentInProgress) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _methodOpen = !_methodOpen || _method != method;
      _method = method;
    });
    if (!_methodOpen) return;
    if (method == _PaymentMethod.upi && _upiApps == null && !_loadingUpiApps) {
      unawaited(_loadUpiApps());
    } else if (method == _PaymentMethod.netbanking && !_preparingMembership) {
      unawaited(_prepareBanks());
    }
  }

  Future<void> _prepareBanks() async {
    if (_banks.isNotEmpty) return;
    if (_checkout == null) await _prepare();
    final checkout = _checkout;
    if (mounted && checkout != null && _canPay(checkout)) await _loadBanks();
  }

  Future<void> _loadUpiApps() async {
    setState(() => _loadingUpiApps = true);
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;
    Map<String, String>? apps;
    if (isAndroid) {
      try {
        apps = await _upiHandoff
            .invokeMapMethod<String, String>('listApps')
            .timeout(const Duration(seconds: 2));
      } on Exception {
        // Fall back to payment SDK discovery if the native channel fails.
      }
    }
    if (apps == null || apps.isEmpty) {
      apps = await _loadSdkUpiApps() ?? apps;
    }
    if (!mounted) return;
    setState(() {
      _upiApps = apps;
      _upiIcons = {};
      _upiApp = apps?.containsKey(_upiApp) == true ? _upiApp : null;
      _loadingUpiApps = false;
    });
    if (isAndroid && apps != null && apps.isNotEmpty) {
      unawaited(_loadUpiIcons(apps));
    }
  }

  Future<Map<String, String>?> _loadSdkUpiApps() async {
    try {
      final available = await Razorpay().getAppsWhichSupportUpi().timeout(
        const Duration(seconds: 5),
      );
      return switch (available) {
        Map() => {
          for (final entry in available.entries)
            if (entry.key is String && entry.value is String)
              entry.key as String: entry.value as String,
        },
        List() => {
          for (final app in available.whereType<String>())
            app: switch (app.toLowerCase()) {
              'tez' || 'gpay' => 'Google Pay',
              'phonepe' => 'PhonePe',
              'paytmmp' || 'paytm' => 'Paytm',
              'bhim' => 'BHIM',
              'credpay' || 'cred' => 'CRED',
              'amazonpay' => 'Amazon Pay',
              _ => app,
            },
        },
        _ => null,
      };
    } on Exception {
      return null;
    }
  }

  Future<void> _loadUpiIcons(Map<String, String> apps) async {
    try {
      final icons = await _upiHandoff.invokeMapMethod<String, Uint8List>(
        'appIcons',
        {'packages': apps.keys.toList()},
      );
      if (mounted && identical(_upiApps, apps) && icons != null) {
        setState(() => _upiIcons = icons);
      }
    } on Exception {
      // App selection remains available with the standard icons.
    }
  }

  Future<void> _checkStatus() {
    if (widget.billMembership == null &&
        _checkout!.amountPaise != widget.plan.pricePaise &&
        _checkout!.status != MembershipCheckoutStatus.succeeded) {
      return _prepare();
    }
    return _run(() async {
      final checkout = _checkout!;
      if (checkout.status == MembershipCheckoutStatus.succeeded) {
        await _showCheckout(checkout);
        return;
      }
      await _showCheckout(
        await widget.model.repository.verifyCheckout(checkout.id),
      );
    });
  }

  Map<String, Object?> _cardOptions() {
    final expiry = _cardExpiry.text;
    return {
      'card[name]': _cardName.text.trim(),
      'card[number]': _cardNumber.text,
      'card[expiry_month]': int.parse(expiry.substring(0, 2)),
      'card[expiry_year]': int.parse(expiry.substring(2)),
      'card[cvv]': _cardCvv.text,
    };
  }

  Future<Map<dynamic, dynamic>?> _openRazorpay(
    MembershipCheckout checkout,
    AccountProfile profile, {
    String? upiApp,
  }) {
    final email = profile.email;
    final order = <String, Object?>{
      'key': checkout.keyId,
      'order_id': checkout.orderId,
      'amount': checkout.amountPaise,
      'currency': 'INR',
    };
    final result = _sdk.invokeMapMethod<dynamic, dynamic>('submit', {
      ...order,
      'email': email,
      'contact': AccountProfile.cleanMobile(profile.mobile),
      'method': _method.name,
      'description': checkout.bill == null
          ? '${checkout.plan.name} at ${checkout.businessName}'
          : 'Bill payment at ${checkout.businessName}',
      'display_logo': '0',
      if (upiApp != null) ...{
        '_[flow]': 'intent',
        'upi_app_package_name': upiApp,
      },
      if (_method == _PaymentMethod.card) ..._cardOptions(),
      if (_method == _PaymentMethod.netbanking) 'bank': _bank,
    });
    if (_method == _PaymentMethod.card) _cardCvv.clear();
    return result;
  }

  Future<void> _pay() async {
    if (_busy || _loadingMethod) return;
    final profile = widget.model.profile;
    if (!profile.isComplete) {
      final edit = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Update your profile to continue'),
          content: const Text(
            'Add your name, email address, mobile number, and location before paying.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Update profile'),
            ),
          ],
        ),
      );
      if (mounted && edit == true) {
        await editCustomerProfile(context, widget.model);
      }
      return;
    }
    final upiApp = _method == _PaymentMethod.upi ? _upiApp : null;
    if ((_method == _PaymentMethod.upi && upiApp == null) ||
        (_method == _PaymentMethod.netbanking && _bank == null)) {
      return;
    }
    if (_form.currentState?.validate() != true) {
      await _reveal(_paymentFields, nearEnd: true);
      return;
    }
    final repository = widget.model.repository;
    await _run(() async {
      final quote = widget.quote;
      final checkout = _checkout ?? await widget.prepareBill!(quote!);
      if (_checkout == null) {
        await _showCheckout(checkout);
        if (!mounted || !_canPay(checkout)) return;
        if (checkout.amountPaise != quote!.payablePaise) {
          throw const AccountException(
            'The total changed. Review it before paying.',
          );
        }
      }
      final verified = await repository.verifyCheckout(
        checkout.id,
        starting: true,
      );
      await _showCheckout(verified);
      if (!mounted || !_canPay(verified)) return;
      if (verified.testMode != checkout.testMode ||
          !verified.keyId.startsWith(
            verified.testMode ? 'rzp_test_' : 'rzp_live_',
          )) {
        throw const AccountException(
          'The checkout changed. Reopen it to continue.',
        );
      }

      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => _needsStatusCheck = true);
      Map<dynamic, dynamic>? reply;
      try {
        reply = await _openRazorpay(
          verified,
          profile,
          upiApp: upiApp,
        ).timeout(const Duration(minutes: 3));
      } on TimeoutException {
        // The outcome may still arrive through the order API or webhook.
        return;
      } on PlatformException {
        // Reconcile the order even when the SDK could not return a response.
        reply = {'code': Razorpay.UNKNOWN_ERROR};
      }
      final data = reply?['data'] is Map ? reply!['data'] as Map : reply;
      final paymentId = textValue(data?['razorpay_payment_id']);
      final orderId = textValue(data?['razorpay_order_id']);
      final signature = textValue(data?['razorpay_signature']);
      final callback = paymentId.isNotEmpty && signature.isNotEmpty
          ? (orderId: orderId, paymentId: paymentId, signature: signature)
          : null;
      final code = data?['code'];
      final cancelled =
          code == Razorpay.PAYMENT_CANCELLED ||
          data?['error'] == 'Payment cancelled by user' ||
          data?['metadata.reason'] == 'payment_cancelled' ||
          data?['reason'] == 'payment_cancelled';
      final outcome = cancelled
          ? 'cancelled'
          : reply != null && paymentId.isEmpty
          ? 'failed'
          : null;

      await _showCheckout(
        await repository.verifyCheckout(
          verified.id,
          callback: callback,
          outcome: outcome,
        ),
      );
    });
  }

  bool _canPay(MembershipCheckout checkout) =>
      !_needsStatusCheck &&
      switch (checkout.status) {
        MembershipCheckoutStatus.ready ||
        MembershipCheckoutStatus.failed ||
        MembershipCheckoutStatus.cancelled => true,
        _ => false,
      };

  Widget _methodFields(_PaymentMethod method) => switch (method) {
    _PaymentMethod.upi => _upiOptions(),
    _PaymentMethod.card => _cardFields(),
    _PaymentMethod.netbanking when _loadingBanks || _preparingMembership =>
      LoadingSkeleton(
        label: _preparingMembership ? 'Preparing checkout' : 'Loading banks',
        child: const SkeletonBlock(height: 56),
      ),
    _PaymentMethod.netbanking when _banks.isEmpty => OutlinedButton(
      onPressed: _busy ? null : _prepareBanks,
      child: const Text('Load banks'),
    ),
    _PaymentMethod.netbanking => DropdownButtonFormField<String>(
      key: const ValueKey('checkout-bank'),
      initialValue: _bank,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Bank'),
      items: [
        for (final entry in _banks.entries)
          DropdownMenuItem(
            value: entry.key,
            child: Text(entry.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      validator: (value) => value == null ? 'Choose a bank.' : null,
      onChanged: _busy ? null : (value) => setState(() => _bank = value),
    ),
  };

  Widget _cardFields() => Column(
    spacing: 10,
    children: [
      TextFormField(
        controller: _cardName,
        enabled: !_paymentInProgress,
        decoration: const InputDecoration(labelText: 'Name on card'),
        enableIMEPersonalizedLearning: false,
        validator: (value) => value == null || value.trim().isEmpty
            ? 'Enter the cardholder name.'
            : null,
      ),
      _cardDigits(
        _cardNumber,
        'Card number',
        19,
        (value) => value.length < 13 ? 'Enter a valid card number.' : null,
      ),
      _cardDigits(_cardExpiry, 'Expiry (MMYY)', 4, (value) {
        if (value.length != 4) return 'Enter the expiry as MMYY.';
        final month = int.parse(value.substring(0, 2));
        final year = 2000 + int.parse(value.substring(2));
        final now = DateTime.now();
        if (month < 1 || month > 12) return 'Enter a valid expiry month.';
        if (DateTime(
          year,
          month + 1,
        ).isBefore(DateTime(now.year, now.month, now.day))) {
          return 'This card has expired.';
        }
        return null;
      }),
      _cardDigits(
        _cardCvv,
        'Security code',
        4,
        (value) => value.length < 3 ? 'Enter the card security code.' : null,
        obscureText: true,
      ),
    ],
  );

  Widget _cardDigits(
    TextEditingController controller,
    String label,
    int length,
    String? Function(String) validate, {
    bool obscureText = false,
  }) => TextFormField(
    controller: controller,
    enabled: !_paymentInProgress,
    decoration: InputDecoration(labelText: label),
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(length),
    ],
    obscureText: obscureText,
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: false,
    validator: (value) => validate(value ?? ''),
  );

  Widget _paymentMethods() => Column(
    key: _paymentFields,
    spacing: 10,
    children: [
      for (final method in _PaymentMethod.values)
        CustomerCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                leading: Icon(method.icon, color: customerInk),
                title: Text(
                  method.label,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(switch (method) {
                  _PaymentMethod.upi => 'Pay with a UPI app',
                  _PaymentMethod.card => 'Pay with a credit or debit card',
                  _PaymentMethod.netbanking => 'Pay through your bank',
                }),
                trailing: Icon(
                  _methodOpen && _method == method
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                ),
                enabled: !_paymentInProgress,
                selected: _methodOpen && _method == method,
                onTap: () => _selectMethod(method),
              ),
              if (_methodOpen && _method == method)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: _methodFields(method),
                ),
            ],
          ),
        ),
    ],
  );

  Widget _upiOptions() {
    if (_loadingUpiApps) {
      return const LoadingSpinner(label: 'Finding UPI apps');
    }
    final apps = _upiApps ?? const <String, String>{};
    if (apps.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _upiApps == null
                ? 'Could not load UPI apps. Try refreshing the list.'
                : 'No UPI apps are available on this phone.',
            style: const TextStyle(color: customerMuted),
          ),
          TextButton(
            onPressed: _loadUpiApps,
            child: const Text('Refresh apps'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final app in apps.entries) ...[
          const Divider(height: 1, color: customerLine),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: ListTile(
              leading: _upiIcon(app.key),
              title: Text(
                app.value,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              trailing: Icon(
                app.key == _upiApp
                    ? Icons.check_circle_outline
                    : Icons.chevron_right,
                color: customerMuted,
              ),
              selected: app.key == _upiApp,
              selectedTileColor: customerTint,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(customerControlRadius),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              minTileHeight: 64,
              enabled: !_paymentInProgress,
              onTap: () => setState(() {
                _upiApp = app.key == _upiApp ? null : app.key;
              }),
            ),
          ),
        ],
      ],
    );
  }

  Widget _upiIcon(String appId) {
    final bytes = _upiIcons[appId];
    const fallback = Icon(Icons.account_balance_wallet_outlined, size: 22);
    return Container(
      width: 54,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: customerLine),
        borderRadius: BorderRadius.circular(10),
      ),
      child: bytes == null
          ? fallback
          : Image.memory(
              bytes,
              width: 32,
              height: 32,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: widget.model, builder: _buildCheckout);

  Widget _buildCheckout(BuildContext context, Widget? child) {
    final checkout = _checkout;
    final bill = widget.billMembership;
    final quote = checkout?.bill ?? widget.quote;
    final testMode =
        checkout?.testMode ?? widget.business?.checkoutTestMode ?? false;
    final plan = checkout?.plan ?? widget.plan;
    final payablePaise =
        checkout?.amountPaise ??
        quote?.payablePaise ??
        (bill == null ? plan.pricePaise : null);
    final price = payablePaise == null ? '—' : moneyLabel(payablePaise);
    final payable = checkout == null
        ? bill != null && (quote?.payablePaise ?? 0) >= 100
        : _canPay(checkout);
    final profile = widget.model.profile;
    final needsProfile = !profile.isComplete;
    final billPaid =
        bill != null && checkout?.status == MembershipCheckoutStatus.succeeded;
    final statusTitle = _needsStatusCheck
        ? 'Payment confirmation pending'
        : switch (checkout?.status) {
            MembershipCheckoutStatus.pending => 'Payment confirmation pending',
            MembershipCheckoutStatus.failed => 'Payment failed',
            MembershipCheckoutStatus.succeeded =>
              checkout!.refundedAmountPaise >= checkout.amountPaise &&
                      checkout.refundedAmountPaise > 0
                  ? 'Payment refunded'
                  : checkout.refundedAmountPaise > 0
                  ? 'Payment partially refunded'
                  : 'Payment verified',
            _ => null,
          };
    return Scaffold(
      appBar: AppBar(
        title: Text(bill == null ? 'Membership checkout' : 'Pay Bill'),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: Form(
                key: _form,
                child: CustomerPageBody(
                  controller: _scroll,
                  children: [
                    if (widget.billEntry case final entry? when !billPaid)
                      entry(
                        context,
                        checkout?.bill,
                        _busy ||
                            _loadingMethod ||
                            _needsStatusCheck ||
                            checkout?.status ==
                                MembershipCheckoutStatus.pending,
                        false,
                      ),
                    if (bill == null) ...[
                      MembershipBanner(
                        logo: widget.business!.logo,
                        business:
                            checkout?.businessName ?? widget.business!.name,
                        planName: plan.name,
                        highlight: price,
                        detail: plan.validity.isEmpty
                            ? ''
                            : 'Valid for ${plan.validity}',
                      ),
                      const SizedBox(height: 10),
                      CustomerCard(
                        child: Column(
                          children: [
                            CustomerLabelValue('Membership price', price),
                            const Divider(color: customerLine),
                            CustomerLabelValue('Total payable', price),
                          ],
                        ),
                      ),
                    ],
                    if (testMode && !billPaid) ...[
                      const SizedBox(height: 12),
                      const CustomerMessage(
                        icon: Icons.info_outline,
                        title: 'Test checkout',
                        detail: 'Use the test options below to simulate a payment without a charge.',
                      ),
                    ] else if (bill == null) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'One-time payment for this membership.',
                        style: TextStyle(color: customerMuted),
                      ),
                    ],
                    if (_busy) ...[
                      const SizedBox(height: 12),
                      LoadingSpinner(
                        label: checkout == null
                            ? 'Preparing checkout'
                            : 'Processing payment',
                      ),
                    ],
                    if (!_supported) ...[
                      const SizedBox(height: 12),
                      const CustomerMessage(
                        icon: Icons.info_outline,
                        title: 'Checkout is available on Android and iOS',
                      ),
                    ],
                    if (statusTitle != null) ...[
                      const SizedBox(height: 12),
                      CustomerMessage(
                        icon: Icons.info_outline,
                        title: statusTitle,
                        detail: payable
                            ? 'You can try again using the same order.'
                            : checkout?.status ==
                                  MembershipCheckoutStatus.succeeded
                            ? null
                            : bill != null
                            ? 'Check the status before trying to pay again.'
                            : 'Check the status before retrying. Your membership activates after payment is confirmed.',
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      CustomerMessage(
                        key: _checkoutNotice,
                        icon: Icons.error_outline,
                        title: 'Checkout needs attention',
                        detail: _error,
                      ),
                    ],
                    if (billPaid) ...[
                      const SizedBox(height: 12),
                      CustomerCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const CustomerHeader('Bill receipt', section: true),
                            const SizedBox(height: 7),
                            if (quote != null) ...[
                              CustomerLabelValue(
                                'Bill amount',
                                moneyLabel(quote.amountPaise),
                              ),
                              CustomerLabelValue(
                                'Membership discount',
                                moneyLabel(quote.discountPaise),
                              ),
                            ],
                            CustomerLabelValue('Amount paid', price),
                            if (checkout!.refundedAmountPaise > 0)
                              CustomerLabelValue(
                                'Refunded',
                                moneyLabel(checkout.refundedAmountPaise),
                              ),
                            if (checkout.orderId.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              const Text('Order reference'),
                              SelectableText(checkout.orderId),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      _BillRewardsReceipt(
                        checkout: checkout,
                        membership: _verifiedBillMembership,
                        now: widget.model.now,
                      ),
                    ],
                    if (_supported &&
                        (payable || _choosingDuringPreparation)) ...[
                      const SizedBox(height: 18),
                      const CustomerHeader('Payment method', section: true),
                      const SizedBox(height: 8),
                      _paymentMethods(),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: !_supported
          ? null
          : MembershipAction(
              label: billPaid
                  ? 'Done'
                  : _busy
                  ? 'Please wait…'
                  : payable
                  ? 'Pay $price'
                  : checkout != null
                  ? 'Check payment status'
                  : bill == null
                  ? 'Retry checkout'
                  : 'Pay',
              onPressed: _busy || _loadingMethod
                  ? null
                  : billPaid
                  ? () => _run(widget.onBillDone!)
                  : checkout != null && !payable
                  ? _checkStatus
                  : bill == null && checkout == null
                  ? _prepare
                  : payable &&
                        (needsProfile ||
                            (_methodOpen &&
                                (_method != _PaymentMethod.upi ||
                                    _upiApp != null) &&
                                (_method != _PaymentMethod.netbanking ||
                                    _bank != null)))
                  ? _pay
                  : null,
            ),
    );
  }
}

class _BillRewardsReceipt extends StatelessWidget {
  const _BillRewardsReceipt({
    required this.checkout,
    required this.membership,
    required this.now,
  });

  final MembershipCheckout checkout;
  final Future<CustomerMembership?>? membership;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final progress = checkout.rewardProgress;
    final minimum = checkout.plan.minimumBillPaise;
    final visit = switch (progress?.visit) {
      'counted' => 'This bill payment counted toward your streak.',
      'belowMinimum' when checkout.plan.rewards != null => null,
      'belowMinimum' when minimum > 0 =>
        'This bill was below the ${membershipAmountLabel(minimum)} plan minimum.',
      'belowMinimum' => 'This bill did not qualify for visit credit.',
      'alreadyCounted' =>
        'Your first bill payment for this month already counted.',
      'maximumReached' => 'Your streak was already at its maximum level.',
      'outsideMembership' =>
        'This bill was paid outside the membership period.',
      'refunded' => 'A fully refunded bill earns no streak credit.',
      _ => null,
    };

    return CustomerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          const CustomerHeader('Rewards from this bill', section: true),
          if (progress?.spendPaise case final spend?)
            CustomerLabelValue(
              'Spend Rewards credited',
              membershipAmountLabel(spend),
            ),
          if (visit != null) Text(visit),
          if (progress?.unlockedDiscount == true) ...[
            CustomerLabelValue(
              'New total discount',
              discountLabel(progress!.discountAfter!),
            ),
            const Text('Available on future eligible bills.'),
          ] else if (membership != null)
            FutureBuilder<CustomerMembership?>(
              future: membership,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator(
                    semanticsLabel: 'Loading membership progress',
                  );
                }
                final record = snapshot.data;
                final goal = record == null
                    ? null
                    : nextCustomerDiscount(record, now);
                if (goal == null) {
                  return const Text(
                    'See your Membership Passport for current progress.',
                  );
                }
                final action = goal.availableAt?.isAfter(now) ?? false
                    ? 'Pay a bill when your next streak month begins'
                    : customerDiscountGoalAction(goal);
                return Text(
                  '$action to reach ${discountLabel(goal.discount)}.',
                );
              },
            )
          else
            Text(
              checkout.testMode
                  ? 'Test payments do not earn rewards.'
                  : 'See your Membership Passport for current progress.',
            ),
        ],
      ),
    );
  }
}
