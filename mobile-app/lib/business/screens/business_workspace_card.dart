import 'package:flutter/material.dart';

import '../design/subberry_theme.dart';
import '../models/business_access.dart';
import 'business_module_components.dart';

class BusinessProfileEditStatusCard extends StatelessWidget {
  const BusinessProfileEditStatusCard({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (title, message) = switch (status) {
      'rejected' => (
        'Business edit request rejected',
        'Your approved details are still active. Open Notifications for the reviewer’s remarks.',
      ),
      'corrections_requested' => (
        'Corrections requested for business edits',
        'Your approved details are still active. Check the reviewer’s remarks in Notifications before editing again.',
      ),
      'legacy_pending' => (
        'Business edit request under review',
        'The team is reviewing the changes you submitted. Your verified bank details are available below.',
      ),
      _ => (
        'Business edit request under review',
        'Your approved business details and bank verification are still active.',
      ),
    };
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: SubberryStyles.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(message, style: const TextStyle(color: SubberryColors.muted)),
        ],
      ),
    );
  }
}

class BusinessWorkspaceCard extends StatelessWidget {
  const BusinessWorkspaceCard({
    super.key,
    required this.workspace,
    required this.onOpenRegistration,
    required this.onRefresh,
    this.onWithdraw,
    this.hasDraft = false,
    this.checking = false,
    this.withdrawing = false,
    this.error,
  });

  final BusinessWorkspaceResolution workspace;
  final VoidCallback onOpenRegistration;
  final VoidCallback onRefresh;
  final VoidCallback? onWithdraw;
  final bool hasDraft;
  final bool checking;
  final bool withdrawing;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final (
      title,
      message,
      icon,
      actionLabel,
      action,
    ) = switch (workspace.status) {
      BusinessWorkspaceStatus.registrationRequired => (
        workspace.withdrawn
            ? 'Application withdrawn'
            : hasDraft
            ? 'Registration in progress'
            : 'Set up your business',
        workspace.message ??
            (workspace.withdrawn
                ? 'Your saved details are ready to update and resubmit.'
                : hasDraft
                ? 'Your draft is saved and ready to finish.'
                : 'Start now and save a draft anytime.'),
        Icons.storefront_outlined,
        hasDraft ? 'Continue registration' : 'Register your business',
        onOpenRegistration,
      ),
      BusinessWorkspaceStatus.pending => (
        'Pending verification',
        'The Subberry team is reviewing your registration.',
        Icons.hourglass_top_rounded,
        'Check verification status',
        onRefresh,
      ),
      BusinessWorkspaceStatus.correctionsRequested => (
        'Corrections requested',
        workspace.message ?? 'Update your registration and submit it again.',
        Icons.info_outline_rounded,
        'Update and resubmit',
        onOpenRegistration,
      ),
      BusinessWorkspaceStatus.rejected => (
        'Application rejected',
        workspace.message ?? 'Update your registration and submit it again.',
        Icons.info_outline_rounded,
        'Update and resubmit',
        onOpenRegistration,
      ),
      BusinessWorkspaceStatus.suspended => (
        'Workspace unavailable',
        workspace.message ?? 'Contact Subberry support about this suspension.',
        Icons.block_rounded,
        'Retry access check',
        onRefresh,
      ),
      BusinessWorkspaceStatus.authorizationRepairRequired ||
      BusinessWorkspaceStatus.approved => (
        'Business access needs review',
        workspace.message ??
            'An authorized administrator must verify your workspace access.',
        Icons.admin_panel_settings_outlined,
        'Retry access check',
        onRefresh,
      ),
    };
    final businessName = workspace.business['name'];
    final statusCard = Container(
      padding: const EdgeInsets.all(16),
      decoration: SubberryStyles.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BusinessVerificationStatusHeading(title: title, icon: icon),
          if (businessName is String && businessName.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              businessName,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
          const SizedBox(height: 8),
          Text(message, style: const TextStyle(color: SubberryColors.muted)),
          if (error != null) ...[
            const SizedBox(height: 8),
            Text(error!, style: const TextStyle(color: SubberryColors.error)),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: checking || withdrawing ? null : action,
            child: Text(checking ? 'Checking status…' : actionLabel),
          ),
          if (workspace.status == BusinessWorkspaceStatus.pending &&
              onWithdraw != null) ...[
            const SizedBox(height: 8),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: SubberryColors.error,
              ),
              onPressed: checking || withdrawing ? null : onWithdraw,
              child: Text(
                withdrawing ? 'Withdrawing…' : 'Withdraw application',
              ),
            ),
          ],
        ],
      ),
    );
    return switch (workspace.status) {
      BusinessWorkspaceStatus.registrationRequired ||
      BusinessWorkspaceStatus.pending ||
      BusinessWorkspaceStatus.correctionsRequested ||
      BusinessWorkspaceStatus.rejected => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          statusCard,
          const SizedBox(height: 18),
          BusinessSetupGuide(status: workspace.status),
        ],
      ),
      _ => statusCard,
    };
  }
}

class BusinessSetupGuide extends StatelessWidget {
  const BusinessSetupGuide({super.key, required this.status, this.bankStatus});

  final BusinessWorkspaceStatus status;
  final String? bankStatus;

  @override
  Widget build(BuildContext context) {
    final inReview = status == BusinessWorkspaceStatus.pending;
    final approved = status == BusinessWorkspaceStatus.approved;
    final needsUpdate =
        status == BusinessWorkspaceStatus.correctionsRequested ||
        status == BusinessWorkspaceStatus.rejected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const BusinessSectionHeading(title: 'Setup checklist'),
        const SizedBox(height: 10),
        Container(
          decoration: SubberryStyles.card,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Column(
            children: [
              _SetupStep(
                icon: inReview || approved
                    ? Icons.check_rounded
                    : Icons.assignment_outlined,
                title: 'Business registration',
                detail: inReview || approved
                    ? 'Application submitted.'
                    : needsUpdate
                    ? 'Update your application and send it back for review.'
                    : 'Add your business name and any supporting details.',
                current: !inReview && !approved,
                completed: inReview || approved,
              ),
              const Divider(height: 1),
              _SetupStep(
                icon: approved
                    ? Icons.check_rounded
                    : Icons.verified_user_outlined,
                title: 'Application review',
                detail: approved
                    ? 'Business approved.'
                    : inReview
                    ? 'You’ll get an in-app notification when your status changes.'
                    : 'Subberry reviews your application after you submit it.',
                current: inReview,
                completed: approved,
              ),
              const Divider(height: 1),
              _SetupStep(
                icon: Icons.account_balance_outlined,
                title: 'Bank verification',
                detail: approved
                    ? switch (bankStatus) {
                        'pending' => 'Your bank details are under review.',
                        'rejected' => 'Update and resubmit your bank details.',
                        'unavailable' =>
                          'Bank verification is currently unavailable.',
                        _ => 'Verify your bank account to publish plans.',
                      }
                    : 'Verify your bank account after approval to publish plans.',
                current: approved,
              ),
            ],
          ),
        ),
        if (!approved) ...[
          const SizedBox(height: 18),
          const BusinessSectionHeading(title: 'Available after approval'),
          const SizedBox(height: 10),
          const _WorkspacePreview(),
        ],
      ],
    );
  }
}

class _SetupStep extends StatelessWidget {
  const _SetupStep({
    required this.icon,
    required this.title,
    required this.detail,
    this.current = false,
    this.completed = false,
  });

  final IconData icon;
  final String title;
  final String detail;
  final bool current;
  final bool completed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: completed
                  ? SubberryColors.successSurface
                  : current
                  ? SubberryColors.selection
                  : SubberryColors.surface,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icon,
              size: 18,
              color: completed ? SubberryColors.success : SubberryColors.ink,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                semanticsLabel: current ? 'Current step, $title' : title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                detail,
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _WorkspacePreview extends StatelessWidget {
  const _WorkspacePreview();

  static const _features = [
    (
      Icons.insights_rounded,
      'Customer insights',
      'See active members, purchases, and revenue.',
    ),
    (
      Icons.card_membership_outlined,
      'Membership plans',
      'Draft a membership and set how discounts grow.',
    ),
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 10.0;
      final canFitTwo =
          constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(300);
      final width = canFitTwo
          ? (constraints.maxWidth - gap) / 2
          : constraints.maxWidth;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final (icon, title, detail) in _features)
            Container(
              width: width,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: SubberryColors.selection,
                borderRadius: SubberryStyles.cardBorder,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, color: SubberryColors.ink, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    detail,
                    style: const TextStyle(
                      color: SubberryColors.muted,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class BusinessVerificationStatusHeading extends StatelessWidget {
  const BusinessVerificationStatusHeading({
    super.key,
    required this.title,
    required this.icon,
  });

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: SubberryColors.selection,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: SubberryColors.action),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(title, style: Theme.of(context).textTheme.titleMedium),
      ),
    ],
  );
}
