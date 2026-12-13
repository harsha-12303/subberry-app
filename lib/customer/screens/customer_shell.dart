import 'package:flutter/material.dart';

import '../../subberry_tab_navigation.dart';
import '../../subberry_theme.dart';
import '../customer_view_model.dart';
import '../data/customer_experience_repository.dart';
import '../models/account_profile.dart';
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

  @override
  Widget build(BuildContext context) => Theme(
    data: subberryTheme(Theme.of(context)),
    child: Builder(
      builder: (context) {
        void openNotifications() => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (context) =>
              CustomerNotificationsScreen(model: _model, asSheet: true),
        );

        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: SubberryTabNavigation(
              selectedIndex: _tab,
              onSelected: _select,
              extendBody: true,
              wrapLabels: true,
              indicatorColor: customerAccent,
              selectedColor: customerInk,
              tabs: [
                for (final home in [true, false])
                  SubberryNavigationTab(
                    id: home ? 'customer-home' : 'customer-explore',
                    label: home ? 'Home' : 'Explore',
                    icon: home ? Icons.home_outlined : Icons.search_rounded,
                    page: ListenableBuilder(
                      listenable: _model,
                      builder: (context, _) => CustomerDiscoveryScreen(
                        home: home,
                        name: _model.profile.name,
                        model: _model,
                        onBusiness: (business) => Navigator.push(
                          context,
                          customerRoute(
                            context,
                            CustomerBusinessScreen(
                              model: _model,
                              business: business,
                              onTab: _select,
                            ),
                          ),
                        ),
                        onNotifications: openNotifications,
                        onSubscriptions: () => _select(2),
                      ),
                    ),
                  ),
                SubberryNavigationTab(
                  id: 'customer-subscriptions',
                  label: 'My Subscriptions',
                  icon: Icons.card_membership_outlined,
                  page: CustomerSubscriptionsScreen(
                    model: _model,
                    onExplore: () => _select(1),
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
