import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../accounts.dart';
import '../business_device_sign_in.dart';
import '../business_firebase.dart';
import '../portal_theme.dart';
import 'design/subberry_theme.dart';
import 'models/business_access.dart';
import 'screens/business_dashboard_screen.dart';
import 'screens/business_bank_review_screen.dart';
import 'screens/business_onboarding_screen.dart';
import 'screens/business_payment_verification.dart';
import 'screens/business_profile_editor.dart';
import 'screens/business_verification_admin_screen.dart';
import 'screens/business_workspace_card.dart';
import 'services/business_applications.dart';
import 'services/firestore_repository.dart';

class BusinessPage extends StatefulWidget {
  const BusinessPage({super.key, required this.connection, required this.user});

  final BusinessFirebase connection;
  final User user;

  @override
  State<BusinessPage> createState() => _BusinessPageState();
}

class _BusinessPageState extends State<BusinessPage> {
  late final _applications = BusinessApplications(widget.connection);
  late final _repository = FirestoreRepository(
    widget.connection.firestore,
    widget.connection.diagnostics,
    widget.connection.functions,
  );
  late var _initialLoad = _loadBusinessPage();
  BusinessWorkspaceResolution? _workspace;
  BusinessAccess? _approvedAccess;
  StreamSubscription<Map<String, dynamic>?>? _workspaceUpdates;
  StreamSubscription<Map<String, dynamic>?>? _paymentUpdates;
  StreamSubscription<List<FirestoreDocument>>? _noticeUpdates;
  String? _watchedBusinessId;
  Map<String, dynamic>? _payment;
  bool _loadingPayment = true;
  Object? _paymentStatusCheck;
  int _unreadNotices = 0;
  bool _needsStatusRefresh = false;
  bool _hasDraft = false;
  bool _checkingStatus = false;
  bool _registrationOpen = false;
  bool _withdrawing = false;
  bool _canReviewApplications = false;
  bool _isSuperAdmin = false;
  String? _statusError;

  Future<void> _loadBusinessPage() async {
    final token = await widget.user.getIdTokenResult(true);
    if (!mounted) return;
    final claims = token.claims;
    final role = claims?['role'];
    _canReviewApplications =
        !widget.user.isAnonymous &&
        claims?['isActive'] == true &&
        (role == 'Super Admin' || role == 'Business Verification Admin');
    _isSuperAdmin = _canReviewApplications && role == 'Super Admin';
    if (!_canReviewApplications) await _resolveWorkspace();
  }

  void _retryInitialLoad() {
    setState(() {
      _initialLoad = _loadBusinessPage();
    });
  }

  Future<void> _resolveWorkspace() async {
    final result = await _applications.resolve();
    var hasDraft = result.hasDraft ?? false;
    String? draftError;
    if (result.workspace.status ==
            BusinessWorkspaceStatus.registrationRequired &&
        result.hasDraft == null) {
      try {
        hasDraft = (await _applications.loadDraft()).exists;
      } catch (error) {
        draftError = accountError(error);
      }
    }
    if (!mounted) return;
    setState(() {
      _workspace = result.workspace;
      _approvedAccess = result.access.canAccessBusiness ? result.access : null;
      _hasDraft = hasDraft;
      _statusError = draftError;
    });
    _watchVerification();
  }

  void _watchVerification() {
    final workspace = _workspace;
    final id =
        workspace?.isTrustedBusinessAccount == true ||
            workspace?.withdrawn == true
        ? workspace?.businessId
        : null;
    if (id == _watchedBusinessId) return;
    _watchedBusinessId = id;
    unawaited(_workspaceUpdates?.cancel());
    unawaited(_paymentUpdates?.cancel());
    unawaited(_noticeUpdates?.cancel());
    _payment = null;
    _loadingPayment = true;
    _paymentStatusCheck = null;
    _unreadNotices = 0;
    if (id == null) return;
    _workspaceUpdates = _repository
        .watchWorkspaceStatus(id)
        .listen(
          (data) {
            if (!mounted || id != _watchedBusinessId) return;
            final current = _workspace;
            final values = [
              data?['status'],
              data?['verificationStatus'],
              data?['approvalStatus'],
            ];
            final status = switch (values) {
              [null, null, null] when data == null => null,
              _
                  when values.contains('suspended') ||
                      values.first == 'inactive' =>
                BusinessWorkspaceStatus.suspended,
              _ when values.contains('withdrawn') =>
                BusinessWorkspaceStatus.registrationRequired,
              _ when values.contains('rejected') =>
                BusinessWorkspaceStatus.rejected,
              _ when values.contains('corrections_requested') =>
                BusinessWorkspaceStatus.correctionsRequested,
              _
                  when data?['published'] == true &&
                      !values.contains('pending') =>
                BusinessWorkspaceStatus.approved,
              _ => BusinessWorkspaceStatus.pending,
            };
            final revisionChanged =
                status != BusinessWorkspaceStatus.approved &&
                data?['registrationRevision'] != current?.registrationRevision;
            if (status != current?.status || revisionChanged) {
              unawaited(_refreshStatus(quiet: true));
            }
          },
          onError: (Object error) {
            if (mounted && id == _watchedBusinessId) {
              unawaited(_refreshStatus(quiet: true));
            }
          },
        );
    _paymentUpdates = _repository
        .watchPaymentVerification(id)
        .listen(
          (data) {
            if (!mounted || id != _watchedBusinessId) return;
            setState(() {
              _payment = data;
              _loadingPayment = false;
            });
          },
          onError: (Object error) {
            if (!mounted || id != _watchedBusinessId) return;
            setState(() {
              _payment = const {'status': 'unavailable'};
              _loadingPayment = false;
            });
          },
        );
    if (_approvedAccess == null ||
        _approvedAccess?.role == BusinessRole.owner) {
      _noticeUpdates = _repository.watchVerificationNotices(id).listen((
        notices,
      ) {
        if (!mounted || id != _watchedBusinessId) return;
        setState(() {
          _unreadNotices = notices
              .where((item) => item.data['read'] != true)
              .length;
        });
      }, onError: (Object error) {});
    }
  }

  Future<void> _refreshStatus({bool quiet = false}) async {
    if (_checkingStatus || _registrationOpen || _withdrawing) {
      _needsStatusRefresh = true;
      return;
    }
    _needsStatusRefresh = false;
    _checkingStatus = true;
    if (!quiet) setState(() => _statusError = null);
    try {
      await _resolveWorkspace();
    } catch (error) {
      if (mounted && !quiet) setState(() => _statusError = accountError(error));
    } finally {
      if (mounted) {
        setState(() => _checkingStatus = false);
        if (_needsStatusRefresh) unawaited(_refreshStatus(quiet: true));
      }
    }
  }

  Future<void> _refreshPaymentStatus() async {
    final id = _watchedBusinessId;
    if (id == null || _paymentStatusCheck != null) return;

    final check = Object();
    final previousPayment = _payment;
    setState(() => _paymentStatusCheck = check);
    try {
      final payment = await _repository.getPaymentVerification(id);
      if (mounted &&
          _paymentStatusCheck == check &&
          identical(_payment, previousPayment)) {
        setState(() => _payment = payment);
      }
    } catch (_) {
      if (mounted && _paymentStatusCheck == check) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not check bank verification.')),
        );
      }
    } finally {
      if (mounted && _paymentStatusCheck == check) {
        setState(() => _paymentStatusCheck = null);
      }
    }
  }

  @override
  void dispose() {
    unawaited(_workspaceUpdates?.cancel());
    unawaited(_paymentUpdates?.cancel());
    unawaited(_noticeUpdates?.cancel());
    super.dispose();
  }

  Future<void> _signOut() async {
    try {
      await widget.connection.auth.signOut();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(accountError(error))));
      }
    }
  }

  Future<void> _withdrawApplication() async {
    final workspace = _workspace;
    final businessId = workspace?.businessId;
    if (_withdrawing ||
        _checkingStatus ||
        _registrationOpen ||
        workspace?.status != BusinessWorkspaceStatus.pending ||
        businessId == null) {
      return;
    }

    setState(() => _withdrawing = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Withdraw this application?'),
          content: const Text(
            'This removes your application from the review queue. You can edit your saved details and submit again.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep application'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Withdraw'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      setState(() => _statusError = null);
      final withdrawn = await _applications.withdraw(
        businessId: businessId,
        registrationRevision: workspace?.registrationRevision,
      );
      if (!mounted) return;
      setState(() {
        _workspace = withdrawn;
        _approvedAccess = null;
        _hasDraft = true;
      });
      _watchVerification();
    } catch (error) {
      if (mounted) setState(() => _statusError = accountError(error));
    } finally {
      if (mounted) {
        setState(() => _withdrawing = false);
        if (_needsStatusRefresh) unawaited(_refreshStatus(quiet: true));
      }
    }
  }

  BusinessOnboardingScreen _onboarding({
    required BusinessWorkspaceResolution workspace,
    bool editingProfile = false,
    BusinessRegistrationDraft? initialDraft,
  }) => BusinessOnboardingScreen(
    resolution: workspace.status == BusinessWorkspaceStatus.correctionsRequested
        ? BusinessWorkspaceResolution(
            status: BusinessWorkspaceStatus.rejected,
            businessId: workspace.businessId,
            business: workspace.business,
            message: workspace.message,
            registrationRevision: workspace.registrationRevision,
          )
        : workspace,
    editingProfile: editingProfile,
    onSubmit: (registration, documents, details, logo) => _applications.submit(
      registration,
      documents,
      details,
      logo,
      profileUpdate: editingProfile,
      resumeWithdrawn: workspace.withdrawn,
      registrationRevision: workspace.registrationRevision,
    ),
    onRefresh: () async => (await _applications.resolve()).workspace,
    loadDraft: () => _applications.loadDraft(files: true),
    initialDraft: initialDraft,
    onSaveDetails: (details) => _applications.saveDetails(details, kyc: false),
    onSaveKycDetails: (details) =>
        _applications.saveDetails(details, kyc: true),
    onSaveAttachment: _applications.saveAttachment,
    onRemoveAttachment: _applications.removeAttachment,
    onClearDraft: _applications.clearDraft,
    onLoadDraftDocument: _applications.loadDraftDocument,
    onViewDocument: workspace.businessId == null
        ? null
        : (kind) => _applications.viewDocument(workspace.businessId!, kind),
    initialBusinessPhone:
        widget.user.phoneNumber ?? widget.connection.deviceMobile,
    username: widget.user.displayName,
  );

  Future<void> _openRegistration({bool editingProfile = false}) async {
    final workspace = _workspace;
    if (workspace == null ||
        _registrationOpen ||
        (!editingProfile && _checkingStatus)) {
      return;
    }
    _registrationOpen = true;
    BusinessWorkspaceResolution? result;
    try {
      result = await Navigator.of(context).push<BusinessWorkspaceResolution>(
        businessPageRoute<BusinessWorkspaceResolution>(
          (_) => editingProfile
              ? BusinessProfileEditor(
                  loadWorkspace: () => _resolveEditableWorkspace(workspace),
                  loadDraft: () => _applications.loadDraft(files: true),
                  buildForm: (editableWorkspace, draft) => _onboarding(
                    workspace: editableWorkspace,
                    editingProfile: true,
                    initialDraft: draft,
                  ),
                )
              : _onboarding(workspace: workspace),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(accountError(error))));
      }
    } finally {
      _registrationOpen = false;
    }
    if (!mounted) return;
    if (result != null) {
      setState(() {
        _workspace = result;
        _approvedAccess = null;
        _hasDraft = false;
        _statusError = null;
      });
      _watchVerification();
    }
    if (result == null || _needsStatusRefresh) await _refreshStatus();
  }

  Future<BusinessWorkspaceResolution> _resolveEditableWorkspace(
    BusinessWorkspaceResolution workspace,
  ) async {
    final latest = await _applications.resolve(summaryOnly: false);
    if (latest.access.role == BusinessRole.owner &&
        latest.workspace.businessId == workspace.businessId) {
      return latest.workspace;
    }
    throw const AccountException(
      'This account cannot edit these business details.',
    );
  }

  Future<bool> _editRegisteredBusiness() async {
    final id = _approvedAccess?.businessId;
    if (id == null) return false;
    await _openRegistration(editingProfile: true);
    return mounted && _approvedAccess?.businessId == id;
  }

  void _openPaymentVerification() {
    final businessId = _workspace?.businessId;
    if (businessId == null || _approvedAccess?.role != BusinessRole.owner) {
      return;
    }
    Navigator.of(context).push<void>(
      businessPageRoute<void>(
        (_) => BusinessBankVerificationScreen(
          applications: _applications,
          businessId: businessId,
        ),
      ),
    );
  }

  void _openVerificationNotices(String businessId) {
    Navigator.of(context).push<void>(
      businessPageRoute<void>(
        (_) => BusinessVerificationNoticesScreen(
          businessId: businessId,
          repository: _repository,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _initialLoad,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.done &&
          !snapshot.hasError &&
          _canReviewApplications) {
        return BusinessVerificationAdminScreen(
          loadApplications: _applications.listForReview,
          watchQueue: _repository.watchPendingApplications(),
          onBankReviews: _isSuperAdmin
              ? () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) =>
                        BusinessBankReviewScreen(applications: _applications),
                  ),
                )
              : null,
          reviewApplication: _applications.reviewApplication,
          openDocument: (businessId, kind) async {
            final uri = await _applications.viewDocument(businessId, kind);
            if (!mounted) return;
            if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
              throw const AccountException('Could not open this document.');
            }
          },
          onSignOut: () => unawaited(_signOut()),
        );
      }
      final workspace = _workspace;
      final loading = snapshot.connectionState == ConnectionState.waiting;
      Widget? setupStatus;
      if (!loading && snapshot.hasError) {
        final error = snapshot.error;
        final needsSignIn =
            error is BusinessSignInException ||
            (error is FirebaseAuthException &&
                const {
                  'user-token-expired',
                  'invalid-user-token',
                  'user-not-found',
                }.contains(error.code));
        setupStatus = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PortalNotice(
              needsSignIn
                  ? 'Could not verify your business sign-in.'
                  : error is AccountException
                  ? error.message
                  : 'Could not check your business status.',
            ),
            const SizedBox(height: 12),
            PortalButton(label: 'Try again', onPressed: _retryInitialLoad),
            if (needsSignIn)
              TextButton(
                onPressed: _signOut,
                child: const Text('Sign in again'),
              ),
          ],
        );
      } else if (workspace != null && _approvedAccess == null) {
        setupStatus = BusinessWorkspaceCard(
          workspace: workspace,
          hasDraft: _hasDraft,
          checking: _checkingStatus,
          withdrawing: _withdrawing,
          error: _statusError,
          onOpenRegistration: _openRegistration,
          onRefresh: _refreshStatus,
          onWithdraw: workspace.businessId == null
              ? null
              : _withdrawApplication,
        );
      }
      final payment =
          _payment?['status'] == 'unavailable' ||
              (_payment?['provider'] == 'manual' &&
                  _payment?['registrationRevision'] ==
                      workspace?.registrationRevision)
          ? _payment
          : null;
      return BusinessDashboardScreen(
        access: _approvedAccess ?? const BusinessAccess.none(),
        initialBusiness:
            _approvedAccess != null &&
                workspace?.businessId == _approvedAccess?.businessId
            ? workspace?.business
            : null,
        checkingWorkspace: loading && workspace == null,
        setupStatus: setupStatus,
        verification: _approvedAccess == null
            ? null
            : BusinessPaymentVerificationCard(
                payment: payment,
                loading: _loadingPayment,
                checking: _paymentStatusCheck != null,
                onRefresh: _refreshPaymentStatus,
                onOpen: _approvedAccess?.role == BusinessRole.owner
                    ? _openPaymentVerification
                    : null,
              ),
        canPublish: _approvedAccess != null && payment?['status'] == 'verified',
        unreadVerificationNotices: _unreadNotices,
        onVerificationNotices:
            _watchedBusinessId != null &&
                (_approvedAccess == null ||
                    _approvedAccess?.role == BusinessRole.owner)
            ? () => _openVerificationNotices(_watchedBusinessId!)
            : null,
        repository: _repository,
        onSwitchToCustomer: () => unawaited(_signOut()),
        onSignOut: widget.connection.auth.signOut,
        userName: widget.user.displayName,
        userEmail: isBusinessDeviceEmail(widget.user.email)
            ? null
            : widget.user.email,
        userPhoneNumber:
            widget.user.phoneNumber ?? widget.connection.deviceMobile,
        onEditRegistration: _editRegisteredBusiness,
      );
    },
  );
}
