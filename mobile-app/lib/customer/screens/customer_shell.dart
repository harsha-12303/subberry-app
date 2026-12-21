import 'package:flutter/material.dart';

import '../../subberry_tab_navigation.dart';
import '../../subberry_theme.dart';
import '../../support/support_repository.dart';
import '../../support/support_screens.dart';
import '../customer_view_model.dart';
import '../data/customer_experience_repository.dart';
import '../models/account_profile.dart';
import '../models/customer_business.dart';
import 'customer_account_screens.dart';
import 'customer_business_screen.dart';
import 'customer_components.dart';
import 'customer_discovery_screen.dart';

class CustomerShell extends StatefulWidget {
  const CustomerShell({
    super.key,
    required this.repository,
    required this.uid,
    required this.profile,
    required this.photo,
    required this.saveProfile,
    required this.signOut,
  });

  final CustomerExperienceRepository repository;
  final String uid, photo;
  final AccountProfile profile;
  final Future<void> Function(AccountProfile) saveProfile;
  final Future<void> Function() signOut;

  @override
  State<CustomerShell> createState() => _CustomerShellState();
}

class _CustomerShellState extends State<CustomerShell> {
  late final CustomerViewModel _model;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _model = CustomerViewModel(
      uid: widget.uid,
      repository: widget.repository,
      profile: widget.profile,
      saveProfile: widget.saveProfile,
    )..start();
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (_tab == index) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _tab = index);
  }

  SupportRepository? get _support => switch (widget.repository) {
    FirebaseCustomerExperienceRepository repository => repository.support,
    _ => null,
  };

  void _askBusiness(
    BuildContext context,
    SupportRepository repository,
    CustomerBusiness business,
  ) => openSupportPage(
    context,
    SupportComposeScreen(
      repository: repository,
      uid: widget.uid,
      businessId: business.id,
      businessName: business.name,
    ),
  );

  void _openSupport(BuildContext context, SupportRepository repository) {
    final website = Uri.tryParse(
      const String.fromEnvironment('SUBBERRY_SUPPORT_URL').trim(),
    );
    openSupportPage(
      context,
      SupportInboxScreen(
        repository: repository,
        uid: widget.uid,
        supportWebsite:
            website != null &&
                website.scheme == 'https' &&
                website.host.isNotEmpty
            ? website
            : null,
        onChooseBusiness: () async {
          final business = await Navigator.of(context).push<CustomerBusiness>(
            supportPageRoute<CustomerBusiness>(
              context,
              Builder(
                builder: (routeContext) => CustomerBusinessSearchScreen(
                  model: _model,
                  initialCategory: '',
                  title: 'Choose a business',
                  onBusiness: (business) =>
                      Navigator.pop(routeContext, business),
                ),
              ),
            ),
          );
          if (business != null && context.mounted) {
            _askBusiness(context, repository, business);
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: subberryTheme(Theme.of(context)),
    child: Builder(
      builder: (context) {
        final support = _support;
        void openNotifications() => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (context) => CustomerNotificationsScreen(
            model: _model,
            asSheet: true,
            onSupportTicket: support == null
                ? null
                : (id) => openSupportPage(
                    context,
                    SupportThreadScreen(
                      repository: support,
                      uid: widget.uid,
                      ticketId: id,
                    ),
                  ),
          ),
        );

        void openBusiness(CustomerBusiness business) => Navigator.push(
          context,
          customerRoute(
            context,
            CustomerBusinessScreen(
              model: _model,
              business: business,
              onTab: _select,
              onAskBusiness: support == null
                  ? null
                  : () => _askBusiness(context, support, business),
            ),
          ),
        );

        void browseBusinesses(String category) => Navigator.push(
          context,
          customerRoute(
            context,
            CustomerBusinessSearchScreen(
              model: _model,
              onBusiness: openBusiness,
              initialCategory: category,
            ),
          ),
        );

        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: SubberryTabNavigation(
              selectedIndex: _tab,
              onSelected: _select,
              extendBody: true,
              wrapLabels: true,
              indicatorColor: SubberryPalette.lavenderSoft,
              selectedColor: customerInk,
              tabs: [
                SubberryNavigationTab(
                  id: 'customer-home',
                  label: 'Home',
                  icon: Icons.home_outlined,
                  page: CustomerHomeScreen(
                    model: _model,
                    onBusiness: openBusiness,
                    onNotifications: openNotifications,
                    onWallet: () => _select(1),
                    onBrowse: browseBusinesses,
                  ),
                ),
                SubberryNavigationTab(
                  id: 'customer-subscriptions',
                  label: 'Wallet',
                  icon: Icons.account_balance_wallet_outlined,
                  page: CustomerSubscriptionsScreen(
                    model: _model,
                    onExplore: () => _select(0),
                  ),
                ),
                SubberryNavigationTab(
                  id: 'customer-transactions',
                  label: 'Transactions',
                  icon: Icons.receipt_long_outlined,
                  page: CustomerTransactionsScreen(model: _model),
                ),
                SubberryNavigationTab(
                  id: 'customer-profile',
                  label: 'Profile',
                  icon: Icons.person_outline_rounded,
                  page: ListenableBuilder(
                    listenable: _model,
                    builder: (context, _) => CustomerProfileScreen(
                      model: _model,
                      photo: widget.photo,
                      onLogout: widget.signOut,
                      onNotifications: openNotifications,
                      onSupport: support == null
                          ? null
                          : () => _openSupport(context, support),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
