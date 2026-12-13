import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:razorpay_flutter_customui/razorpay_flutter_customui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../loading_ui.dart';
import '../../accounts.dart';
import '../customer_view_model.dart';
import '../models/customer_business.dart';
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
       prepareBill = null;

  CustomerMembershipCheckoutScreen.bill({
    super.key,
    required this.model,
    required CustomerMembership membership,
    required this.quote,
    required Future<MembershipCheckout> Function() this.prepareBill,
  }) : business = null,
       billMembership = membership,
       plan = membership.plan,
       onTab = null;

  final CustomerViewModel model;
  final CustomerBusiness? business;
  final CustomerMembership? billMembership;
  final CustomerBillQuote? quote;
  final Future<MembershipCheckout> Function()? prepareBill;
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
  static const _managedSdk = MethodChannel('razorpay_flutter');
  static const _upiHandoff = MethodChannel('subberry/upi');
  final _form = GlobalKey<FormState>();
  final _paymentFields = GlobalKey();
  final _checkoutNotice = GlobalKey();
  final _scroll = ScrollController();
  late final AppLifecycleListener _lifecycle;
  MembershipCheckout? _checkout;
  _PaymentMethod _method = _PaymentMethod.upi;
  late bool _methodOpen = widget.billMembership == null;
  String _testCard = '4100280000001007';
  Map<String, String> _banks = {};
  Map<String, String>? _upiApps;
  String? _upiApp;
  String? _bank;
  String? _error;
  bool _busy = false;
  bool _loadingBanks = false;
  bool _loadingUpiApps = false;
  bool get _loadingMethod => _loadingBanks || _loadingUpiApps;
  bool _needsStatusCheck = false;
  bool _waitingForUpiReturn = false;

  bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_waitingForUpiReturn) unawaited(_checkStatus());
      },
    );
    if (_supported) unawaited(_prepare());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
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
      if (mounted) setState(() => _busy = false);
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
        : await prepareBill();
    await _showCheckout(checkout);
  });

  Future<void> _showCheckout(MembershipCheckout checkout) async {
    if (!mounted) return;
    setState(() {
      _checkout = checkout;
      _needsStatusCheck = false;
    });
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

  void _selectBillMethod(_PaymentMethod method, bool testMode) {
    if (_busy || _loadingMethod) return;
    setState(() {
      _methodOpen = !_methodOpen || _method != method;
      _method = method;
    });
    if (!_methodOpen) return;
    if (method == _PaymentMethod.upi &&
        _usesBillUpiAppPicker(testMode) &&
        _upiApps == null) {
      unawaited(_loadUpiApps());
    } else if (method == _PaymentMethod.netbanking) {
      unawaited(_loadBanks());
    }
  }

  Future<void> _loadUpiApps() async {
    setState(() => _loadingUpiApps = true);
    Map<String, String>? apps;
    try {
      apps = await _upiHandoff
          .invokeMapMethod<String, String>('listApps')
          .timeout(const Duration(seconds: 5));
    } on Exception {
      // Allow the customer to refresh the list if the lookup fails.
    } finally {
      if (mounted) {
        setState(() {
          _upiApps = apps;
          _loadingUpiApps = false;
        });
      }
    }
  }

  Future<void> _checkStatus() => _run(() async {
    _waitingForUpiReturn = false;
    final checkout = _checkout!;
    if (checkout.status == MembershipCheckoutStatus.succeeded) {
      await _showCheckout(checkout);
      return;
    }
    await _showCheckout(
      await widget.model.repository.verifyCheckout(checkout.id),
    );
  });

  Map<String, Object?> _customOptions() {
    final expiryYear = (DateTime.now().year + 2) % 100;
    return switch (_method) {
      _PaymentMethod.upi => throw StateError('UPI uses a separate handoff.'),
      _PaymentMethod.card => {
        'card[name]': 'Test Customer',
        'card[number]': _testCard,
        'card[expiry_month]': 12,
        'card[expiry_year]': expiryYear,
        'card[cvv]': '123',
      },
      _PaymentMethod.netbanking => {'bank': _bank},
    };
  }

  Future<Map<dynamic, dynamic>?> _openRazorpay(
    MembershipCheckout checkout,
    AccountProfile profile, {
    String? upiApp,
  }) {
    final contact = AccountProfile.cleanMobile(profile.mobile);
    final email = profile.email;
    final order = <String, Object?>{
      'key': checkout.keyId,
      'order_id': checkout.orderId,
      'amount': checkout.amountPaise,
      'currency': 'INR',
    };
    final useManaged =
        (_method == _PaymentMethod.upi && upiApp == null) ||
        (!checkout.testMode && _method == _PaymentMethod.card) ||
        (_method == _PaymentMethod.netbanking && _banks.isEmpty);
    if (useManaged) {
      return _managedSdk.invokeMapMethod<dynamic, dynamic>('open', {
        ...order,
        'name': 'Subberry',
        'description': checkout.bill == null
            ? '${checkout.plan.name} at ${checkout.businessName}'
            : 'Bill payment at ${checkout.businessName}',
        'prefill': {'email': email, 'contact': contact, 'method': _method.name},
        'theme': {'color': '#172554'},
        'retry': {'enabled': false},
        'config': {
          'display': {
            'blocks': {
              'selected': {
                'name': _method.label,
                'instruments': [
                  {'method': _method.name},
                ],
              },
            },
            'sequence': ['block.selected'],
            'preferences': {'show_default_blocks': false},
          },
        },
      });
    }
    return _sdk.invokeMapMethod<dynamic, dynamic>('submit', {
      ...order,
      'email': email,
      'contact': contact,
      'method': _method.name,
      if (upiApp != null) ...{
        '_[flow]': 'intent',
        'upi_app_package_name': upiApp,
      } else
        ..._customOptions(),
    });
  }

  Future<void> _pay() async {
    if (_busy || _loadingMethod) return;
    final profile = widget.model.profile;
    if (!profile.hasPaymentContact) return;
    final checkout = _checkout!;
    final isBill = widget.billMembership != null;
    final upiApp = _method == _PaymentMethod.upi ? _upiApp : null;
    if (isBill &&
        _method == _PaymentMethod.upi &&
        _usesBillUpiAppPicker(checkout.testMode) &&
        upiApp == null) {
      return;
    }
    if (_form.currentState?.validate() != true) {
      await _reveal(_paymentFields, nearEnd: true);
      return;
    }
    if (!isBill &&
        _method == _PaymentMethod.upi &&
        checkout.supportsDirectUpi) {
      await _run(() => _payUpi(checkout, profile));
      return;
    }
    final repository = widget.model.repository;
    await _run(() async {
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

  Future<void> _payUpi(
    MembershipCheckout checkout,
    AccountProfile profile,
  ) async {
    final app = _upiApp;
    if (!checkout.testMode && !await _canOpenUpi(app)) {
      throw const AccountException(
        'Install a UPI app or choose another payment method.',
      );
    }
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _needsStatusCheck = true);
    final repository = widget.model.repository;
    final started = await repository.verifyCheckout(
      checkout.id,
      starting: true,
      upi: (
        email: profile.email,
        contact: AccountProfile.cleanMobile(profile.mobile),
      ),
    );
    if (started.testMode != checkout.testMode) {
      throw const AccountException(
        'The checkout changed. Reopen it to continue.',
      );
    }
    await _showCheckout(started);
    if (!mounted || started.status != MembershipCheckoutStatus.pending) return;
    if (started.testMode) {
      await _showCheckout(await repository.verifyCheckout(started.id));
      return;
    }
    if (started.upiIntentUrl.isEmpty) return;
    final uri = Uri.tryParse(started.upiIntentUrl);
    if (uri == null ||
        uri.scheme != 'upi' ||
        uri.authority != 'pay' ||
        uri.path.isNotEmpty ||
        uri.hasFragment) {
      throw const AccountException(
        'Could not open UPI. Check payment status before trying again.',
      );
    }
    _waitingForUpiReturn = true;
    try {
      final opened = app == null
          ? await launchUrl(uri, mode: LaunchMode.externalApplication)
          : await _upiHandoff.invokeMethod<bool>('launch', {
                  'url': started.upiIntentUrl,
                  'package': app,
                }) ==
                true;
      if (opened) return;
    } on PlatformException {
      // The order still needs to be checked if the app could not open.
    }
    _waitingForUpiReturn = false;
    throw const AccountException(
      'Could not open a UPI app. Check payment status before trying again.',
    );
  }

  Future<bool> _canOpenUpi(String? app) async {
    if (app == null) return canLaunchUrl(Uri.parse('upi://pay'));
    return await _upiHandoff.invokeMethod<bool>('canLaunch', {
          'url': 'upi://pay',
          'package': app,
        }) ==
        true;
  }

  bool _usesBillUpiAppPicker(bool testMode) =>
      !testMode && defaultTargetPlatform == TargetPlatform.android;

  bool _canPay(MembershipCheckout checkout) =>
      !_needsStatusCheck &&
      switch (checkout.status) {
        MembershipCheckoutStatus.ready ||
        MembershipCheckoutStatus.failed ||
        MembershipCheckoutStatus.cancelled => true,
        _ => false,
      };

  Widget _methodFields(bool testMode) => switch (_method) {
    _PaymentMethod.upi => Text(
      _checkout?.supportsDirectUpi != true
          ? 'Continue to choose your UPI app.'
          : testMode
          ? 'Simulate a UPI payment.'
          : 'Continue in your UPI app.',
      style: const TextStyle(color: customerMuted),
    ),
    _PaymentMethod.card when !testMode => const Text(
      'Continue to enter your card details.',
      style: TextStyle(color: customerMuted),
    ),
    _PaymentMethod.card => DropdownButtonFormField<String>(
      key: const ValueKey('test-card'),
      initialValue: _testCard,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Test card'),
      items: const [
        DropdownMenuItem(
          value: '4100280000001007',
          child: Text('Visa ending in 1007'),
        ),
        DropdownMenuItem(
          value: '5500670000001002',
          child: Text('Mastercard ending in 1002'),
        ),
        DropdownMenuItem(
          value: '6527658900001005',
          child: Text('RuPay ending in 1005'),
        ),
      ],
      onChanged: _busy ? null : (value) => setState(() => _testCard = value!),
    ),
    _PaymentMethod.netbanking when _loadingBanks => const LoadingSkeleton(
      label: 'Loading banks',
      child: SkeletonBlock(height: 56),
    ),
    _PaymentMethod.netbanking when _banks.isEmpty => OutlinedButton(
      onPressed: _busy ? null : _loadBanks,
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

  Widget _billPaymentMethods(bool testMode, String price) => Column(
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
                enabled: !_busy && !_loadingMethod,
                onTap: () => _selectBillMethod(method, testMode),
              ),
              if (_methodOpen && _method == method)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: method == _PaymentMethod.upi
                      ? _billUpiOptions(price, testMode)
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 10,
                          children: [
                            _methodFields(testMode),
                            if (method != _PaymentMethod.netbanking ||
                                _banks.isNotEmpty)
                              _billPayButton(
                                price,
                                enabled:
                                    method != _PaymentMethod.netbanking ||
                                    _bank != null,
                              ),
                          ],
                        ),
                ),
            ],
          ),
        ),
    ],
  );

  Widget _billUpiOptions(String price, bool testMode) {
    if (!_usesBillUpiAppPicker(testMode)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          const Text(
            'Choose your UPI app at checkout.',
            style: TextStyle(color: customerMuted),
          ),
          _billPayButton(price),
        ],
      );
    }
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
    return RadioGroup<String>(
      groupValue: _upiApp,
      onChanged: (app) => setState(() => _upiApp = app),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final app in apps.entries) ...[
            const Divider(height: 1, color: customerLine),
            RadioListTile<String>(
              value: app.key,
              title: Text(app.value),
              contentPadding: EdgeInsets.zero,
              enabled: !_busy,
            ),
            if (app.key == _upiApp)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: 45,
                  bottom: 10,
                ),
                child: _billPayButton(price),
              ),
          ],
        ],
      ),
    );
  }

  Widget _billPayButton(String price, {bool enabled = true}) => FilledButton(
    onPressed: !enabled || _busy || _loadingMethod ? null : _pay,
    child: Text('Pay $price'),
  );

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
    final payable = checkout != null && _canPay(checkout);
    final profile = widget.model.profile;
    final needsProfile =
        !profile.hasPaymentContact && (checkout == null || payable);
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
        title: Text(bill == null ? 'Membership checkout' : 'Bill checkout'),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (bill != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: customerContentWidth - 40,
                    ),
                    child: CustomerCard(
                      color: customerTint,
                      padding: EdgeInsets.zero,
                      child: ExpansionTile(
                        title: Text(
                          checkout?.businessName ?? bill.businessName,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: CustomerLabelValue(
                          billPaid
                              ? 'Amount paid'
                              : checkout == null
                              ? 'Estimated total'
                              : 'Total payable',
                          price,
                        ),
                        shape: const Border(),
                        collapsedShape: const Border(),
                        childrenPadding: const EdgeInsets.fromLTRB(
                          16,
                          0,
                          16,
                          12,
                        ),
                        children: [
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
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: Form(
                key: _form,
                child: CustomerPageBody(
                  controller: _scroll,
                  children: [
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
                    if (testMode) ...[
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
                            ? needsProfile
                                  ? null
                                  : 'You can try again using the same order.'
                            : checkout?.status ==
                                  MembershipCheckoutStatus.succeeded
                            ? null
                            : bill != null
                            ? 'Check the status before trying to pay again.'
                            : 'Check the status before retrying. Your membership activates after payment is confirmed.',
                      ),
                    ],
                    if (needsProfile) ...[
                      const SizedBox(height: 12),
                      CustomerMessage(
                        icon: Icons.person_outline,
                        title: 'Update your profile to pay',
                        detail: !AccountProfile.validMobile(profile.mobile)
                            ? 'Update your mobile number in your profile to continue.'
                            : 'Update your email address in your profile to continue.',
                        actionLabel: 'Update profile',
                        onAction: () =>
                            editCustomerProfile(context, widget.model),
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
                    ],
                    if (payable && !needsProfile && bill != null) ...[
                      _billPaymentMethods(testMode, price),
                    ],
                    if (payable && !needsProfile && bill == null) ...[
                      const SizedBox(height: 18),
                      const CustomerHeader('Payment method', section: true),
                      const SizedBox(height: 8),
                      CustomerCard(
                        key: _paymentFields,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            RadioGroup<_PaymentMethod>(
                              groupValue: _method,
                              onChanged: (method) {
                                if (_busy || _loadingBanks || method == null) {
                                  return;
                                }
                                setState(() => _method = method);
                                if (method == _PaymentMethod.netbanking) {
                                  unawaited(_loadBanks());
                                }
                              },
                              child: Column(
                                children: [
                                  for (final method in _PaymentMethod.values)
                                    RadioListTile<_PaymentMethod>(
                                      value: method,
                                      enabled: !_busy && !_loadingBanks,
                                      contentPadding: EdgeInsets.zero,
                                      secondary: Icon(
                                        method.icon,
                                        color: customerAction,
                                      ),
                                      title: Text(method.label),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            _methodFields(testMode),
                            const SizedBox(height: 10),
                            const Text(
                              'Your bank or payment app may ask you to approve the payment.',
                              style: TextStyle(color: customerMuted),
                            ),
                          ],
                        ),
                      ),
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
          : billPaid
          ? MembershipAction(
              label: 'Done',
              onPressed: () => Navigator.pop(context, true),
            )
          : needsProfile || (bill != null && payable)
          ? null
          : MembershipAction(
              label: _busy
                  ? 'Please wait…'
                  : checkout == null
                  ? 'Retry checkout'
                  : payable
                  ? 'Pay $price'
                  : 'Check payment status',
              onPressed: _busy || _loadingBanks
                  ? null
                  : checkout == null
                  ? _prepare
                  : !payable
                  ? _checkStatus
                  : _method == _PaymentMethod.netbanking && _banks.isEmpty
                  ? null
                  : _pay,
            ),
    );
  }
}
