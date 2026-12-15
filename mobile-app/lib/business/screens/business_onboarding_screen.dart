import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../loading_ui.dart';
import '../../accounts.dart';
import '../data/business_categories.dart';
import '../design/business_registration_theme.dart';
import '../models/business_access.dart';
import '../models/business_kyc.dart';
import '../models/business_logo.dart';
import '../models/business_registration_validation.dart';
import '../services/business_applications.dart';
import '../services/draft_autosave.dart';
import 'business_registration_review.dart';
import 'business_pdf_preview.dart';

typedef BusinessRegistrationSubmitter =
    Future<BusinessWorkspaceResolution> Function(
      Map<String, String> values,
      Set<BusinessKycKind> draftDocumentKinds,
      Map<String, String> kycDetails,
      BusinessLogo? logo,
    );

class BusinessOnboardingScreen extends StatefulWidget {
  const BusinessOnboardingScreen({
    super.key,
    required this.resolution,
    required this.onSubmit,
    required this.onRefresh,
    this.onSaveDetails,
    this.onSaveKycDetails,
    this.onSaveAttachment,
    this.onRemoveAttachment,
    this.onClearDraft,
    this.onLoadDraftDocument,
    this.loadDraft,
    this.initialDraft,
    this.onViewDocument,
    this.initialBusinessPhone,
    this.username,
    this.editingProfile = false,
    this.pickLogo = _pickBusinessLogo,
    this.pickDocument = _pickKycDocument,
  });

  final BusinessWorkspaceResolution resolution;
  final BusinessRegistrationSubmitter onSubmit;
  final Future<BusinessWorkspaceResolution> Function() onRefresh;
  final Future<void> Function(Map<String, String>)? onSaveDetails;
  final Future<void> Function(Map<String, String>)? onSaveKycDetails;
  final Future<void> Function(String kind, String name, List<int> bytes)?
  onSaveAttachment;
  final Future<void> Function(String kind)? onRemoveAttachment;
  final Future<void> Function()? onClearDraft;
  final Future<BusinessKycDocument> Function(BusinessKycKind kind)?
  onLoadDraftDocument;
  final Future<BusinessRegistrationDraft> Function()? loadDraft;
  final BusinessRegistrationDraft? initialDraft;
  final Future<Uri> Function(BusinessKycKind kind)? onViewDocument;
  final String? initialBusinessPhone;
  final String? username;
  final bool editingProfile;
  final Future<XFile?> Function() pickLogo;
  final Future<XFile?> Function() pickDocument;

  @override
  State<BusinessOnboardingScreen> createState() =>
      _BusinessOnboardingScreenState();
}

Future<XFile?> _pickBusinessLogo() => openFile(
  acceptedTypeGroups: const [
    XTypeGroup(
      label: 'Business logo',
      extensions: ['jpg', 'jpeg', 'png'],
      mimeTypes: ['image/jpeg', 'image/png'],
      uniformTypeIdentifiers: ['public.jpeg', 'public.png'],
    ),
  ],
);

Future<XFile?> _pickKycDocument() => openFile(
  acceptedTypeGroups: const [
    XTypeGroup(
      label: 'KYC documents',
      extensions: ['pdf', 'jpg', 'jpeg', 'png'],
      mimeTypes: ['application/pdf', 'image/jpeg', 'image/png'],
      uniformTypeIdentifiers: ['com.adobe.pdf', 'public.jpeg', 'public.png'],
    ),
  ],
);

enum _RegistrationSection {
  business(
    'Business',
    'Business Details',
    'Name, category and contact details',
    Icons.storefront_outlined,
  ),
  owner(
    'Owner',
    'Owner Details',
    'Owner or representative details',
    Icons.person_outline_rounded,
  ),
  address(
    'Address',
    'Business Address',
    'Registered address and PIN code',
    Icons.location_on_outlined,
  ),
  kyc(
    'KYC',
    'Business Verification (KYC)',
    'Documents for business verification',
    Icons.verified_user_outlined,
  );

  const _RegistrationSection(
    this.label,
    this.title,
    this.description,
    this.icon,
  );

  final String label;
  final String title;
  final String description;
  final IconData icon;
}

enum _RegistrationPolicy {
  terms('Terms & Conditions', String.fromEnvironment('SUBBERRY_TERMS_URL')),
  privacy('Privacy Policy', String.fromEnvironment('SUBBERRY_PRIVACY_URL'));

  const _RegistrationPolicy(this.title, this.url);

  final String title;
  final String url;
}

const _registrationFieldGroups = {
  _RegistrationSection.business: [
    'businessName',
    'businessEmail',
    'businessPhone',
  ],
  _RegistrationSection.owner: ['ownerName', 'ownerEmail', 'ownerMobile'],
  _RegistrationSection.address: [
    'registeredAddress',
    'state',
    'city',
    'postalCode',
  ],
};

class _BusinessOnboardingScreenState extends State<BusinessOnboardingScreen> {
  final _sectionFormKeys = {
    for (final section in _RegistrationSection.values)
      section: GlobalKey<FormState>(),
  };
  final _declarationsKey = GlobalKey();
  final _reviewedSections = <_RegistrationSection>{};
  final _documentErrors = <BusinessKycKind, String>{};
  final _draftDocumentNames = <BusinessKycKind, String>{};
  final _uploadedPdfs = <BusinessKycKind, BusinessKycDocument>{};
  final _documentReplacements = <BusinessKycKind>{};
  _RegistrationSection? _activeSection;
  bool _sectionWasComplete = false;
  bool _returnToConfirmation = false;
  late final TextEditingController _businessName;
  late final TextEditingController _businessEmail;
  late final TextEditingController _businessPhone;
  late final TextEditingController _ownerName;
  late final TextEditingController _ownerEmail;
  late final TextEditingController _ownerMobile;
  late final TextEditingController _state;
  late final TextEditingController _city;
  late final TextEditingController _postalCode;
  late final TextEditingController _registeredAddress;
  late final Map<String, String> _savedRegistration;
  late BusinessWorkspaceResolution _resolution;
  String? _category;
  String _designation = 'Owner';
  String? _error;
  bool _draftReady = false;
  bool _hasChanges = false;
  bool _saving = false;
  bool _attachmentBusy = false;
  bool _declarationsInvalid = false;
  bool _accurateDeclaration = false;
  bool _termsAccepted = false;
  bool _privacyAccepted = false;
  BusinessLogo? _logo;
  String? _logoError;
  BusinessRegistrationDraft _draft = const BusinessRegistrationDraft();
  late final _autosave = DraftAutosave(_saveDetails, (error) {
    if (mounted) setState(() => _error = error.toString());
  });

  Map<String, TextEditingController> get _registrationControllers => {
    'businessName': _businessName,
    'businessEmail': _businessEmail,
    'businessPhone': _businessPhone,
    'ownerName': _ownerName,
    'ownerEmail': _ownerEmail,
    'ownerMobile': _ownerMobile,
    'state': _state,
    'city': _city,
    'postalCode': _postalCode,
    'registeredAddress': _registeredAddress,
  };

  @override
  void initState() {
    super.initState();
    _resolution = widget.resolution;
    final business = _resolution.business;
    _businessName = TextEditingController(text: _field(business, 'name'));
    _businessEmail = TextEditingController(
      text: _field(business, 'contactEmail'),
    );
    _businessPhone = TextEditingController(
      text: _field(
        business,
        'phone',
        fallback: widget.initialBusinessPhone ?? '',
      ),
    );
    _ownerName = TextEditingController(text: _field(business, 'ownerName'));
    _ownerEmail = TextEditingController(text: _field(business, 'ownerEmail'));
    _ownerMobile = TextEditingController(text: _field(business, 'ownerMobile'));
    _designation = _field(business, 'designation', fallback: 'Owner');
    _state = TextEditingController(text: _field(business, 'state'));
    _city = TextEditingController(text: _field(business, 'city'));
    _postalCode = TextEditingController(text: _field(business, 'postalCode'));
    _registeredAddress = TextEditingController(
      text: _field(business, 'registeredAddress'),
    );
    final category = _field(business, 'category');
    _category = businessCategories.any((item) => item.name == category)
        ? category
        : null;
    _savedRegistration = _registrationValues();
    unawaited(_loadDraft());
  }

  @override
  void dispose() {
    _autosave.flush();
    _businessName.dispose();
    _businessEmail.dispose();
    _businessPhone.dispose();
    _ownerName.dispose();
    _ownerEmail.dispose();
    _ownerMobile.dispose();
    _state.dispose();
    _city.dispose();
    _postalCode.dispose();
    _registeredAddress.dispose();
    super.dispose();
  }

  Future<void> _loadDraft() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final draft = widget.initialDraft ?? await widget.loadDraft?.call();
      if (!mounted) return;
      if (draft != null && draft.exists) {
        _draft = draft;
        if (draft.cleared) _resetDraftFields();
        _logo = draft.logo;
        for (final kind in BusinessKycKind.registrationKinds) {
          if (draft.documentNames[kind] case final name?) {
            _draftDocumentNames[kind] = name;
          }
          if (draft.pdfReplacements.contains(kind)) {
            _documentReplacements.add(kind);
          }
        }
        final values = draft.registration;
        for (final entry in _registrationControllers.entries) {
          if (values[entry.key] case final value?) entry.value.text = value;
        }
        if (values['category'] case final category?) {
          _category = businessCategories.any((item) => item.name == category)
              ? category
              : null;
        }
        if (const [
          'Owner',
          'Partner',
          'Director',
          'Authorized Representative',
        ].contains(values['designation'])) {
          _designation = values['designation']!;
        }
      }
      setState(() {
        _activeSection = _RegistrationSection.business;
        _sectionWasComplete = _completedSections().contains(
          _RegistrationSection.business,
        );
        _draftReady = true;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Map<String, String> _registrationValues() => {
    'businessName': _businessName.text.trim(),
    'category': _category ?? '',
    'businessRegistrationId': _resolution.businessId ?? '',
    'businessEmail': _businessEmail.text.trim(),
    'businessPhone': _businessPhone.text.trim(),
    'ownerName': _ownerName.text.trim(),
    'ownerEmail': _ownerEmail.text.trim(),
    'ownerMobile': _ownerMobile.text.trim(),
    'designation': _designation,
    'state': _state.text.trim(),
    'city': _city.text.trim(),
    'postalCode': _postalCode.text.trim(),
    'registeredAddress': _registeredAddress.text.trim(),
    'operatingAddress':
        _draft.registration['operatingAddress']?.trim().isNotEmpty == true
        ? _draft.registration['operatingAddress']!
        : _draft.cleared
        ? _registeredAddress.text.trim()
        : _field(
            _resolution.business,
            'address',
            fallback: _registeredAddress.text.trim(),
          ),
  };

  Set<_RegistrationSection> _completedSections() {
    final values = _registrationValues();
    return {
      for (final entry in _registrationFieldGroups.entries)
        if (entry.value.every(
              (field) =>
                  validateBusinessRegistrationField(field, values[field]) ==
                  null,
            ) &&
            (_reviewedSections.contains(entry.key) ||
                entry.value.any((field) => values[field]!.isNotEmpty)))
          entry.key,
      if (_documentErrors.isEmpty &&
          _documentReplacements.isEmpty &&
          (_reviewedSections.contains(_RegistrationSection.kyc) ||
              _draftDocumentNames.isNotEmpty ||
              BusinessKycKind.registrationKinds.any(
                (kind) => _submittedDocument(kind) != null,
              )))
        _RegistrationSection.kyc,
    };
  }

  Future<void> _saveDetails(Map<String, String> values) async {
    await widget.onSaveDetails?.call(values);
  }

  void _resetDraftFields() {
    for (final controller in _registrationControllers.values) {
      controller.clear();
    }
    _category = null;
    _designation = 'Owner';
    _logo = null;
    _logoError = null;
    _documentErrors.clear();
    _draftDocumentNames.clear();
    _uploadedPdfs.clear();
    _documentReplacements.clear();
    _reviewedSections.clear();
    _accurateDeclaration = false;
    _termsAccepted = false;
    _privacyAccepted = false;
    _declarationsInvalid = false;
    _hasChanges = false;
  }

  Future<void> _clearDraft() async {
    if (_saving || _attachmentBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear this draft?'),
        content: const Text(
          'This will remove the draft details, logo, and uploaded documents.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear draft'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _autosave.discard();
      await widget.onClearDraft?.call();
      if (!mounted) return;
      setState(() {
        _draft = const BusinessRegistrationDraft(exists: true, cleared: true);
        _resetDraftFields();
        _activeSection = _RegistrationSection.business;
        _sectionWasComplete = false;
      });
    } catch (error) {
      if (mounted) setState(() => _error = accountError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _returnHome() async {
    if (_saving || _attachmentBusy) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _autosave.save(_registrationValues());
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _field(Map<String, dynamic> data, String key, {String fallback = ''}) {
    final value = data[key];
    return value is String && value.trim().isNotEmpty ? value.trim() : fallback;
  }

  Future<void> _preview() async {
    if (_saving ||
        _attachmentBusy ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    FocusScope.of(context).unfocus();

    final currentValues = _registrationValues();
    final invalidSection = _registrationFieldGroups.entries
        .where(
          (section) => section.value.any(
            (field) =>
                validateBusinessRegistrationField(
                  field,
                  currentValues[field],
                ) !=
                null,
          ),
        )
        .firstOrNull
        ?.key;
    if (invalidSection != null) {
      _openSection(invalidSection, showErrors: true);
      return;
    }
    if (!_accurateDeclaration || !_termsAccepted || !_privacyAccepted) {
      setState(() => _declarationsInvalid = true);
      _revealAfterLayout(_declarationsKey.currentContext!);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    late final Map<String, String> values;
    late final Map<String, String> details;
    List<String>? changedFields;
    try {
      if (_resolution.businessId?.trim().isNotEmpty != true) {
        _resolution = await widget.onRefresh();
      }
      if (_resolution.businessId?.trim().isNotEmpty != true) {
        throw const AccountException(
          'Could not load your Business ID. Try again.',
        );
      }
      values = _registrationValues();
      details = _verificationDetails(values);
      if (widget.editingProfile) {
        changedFields = _changedFields(values, details);
        if (changedFields.isEmpty) {
          throw const AccountException(
            'Change a business detail before submitting.',
          );
        }
      }
      await _autosave.save(values);
      await widget.onSaveKycDetails?.call(details);
    } catch (error) {
      if (mounted) setState(() => _error = accountError(error));
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    _RegistrationSection? editSection;
    final resolution = await Navigator.of(context)
        .push<BusinessWorkspaceResolution>(
          MaterialPageRoute(
            builder: (context) => BusinessRegistrationReview(
              changedFields: changedFields,
              sections: _reviewSections(values, (section) {
                editSection = section;
                Navigator.of(context).pop();
              }),
              onSubmit: () => widget.onSubmit(
                values,
                _draftDocumentNames.keys.toSet(),
                details,
                _logo,
              ),
            ),
          ),
        );
    if (!mounted) return;
    if (resolution != null) {
      Navigator.of(context).pop(resolution);
    } else if (editSection != null) {
      _openSection(editSection!);
    }
  }

  Map<String, String> _verificationDetails(
    Map<String, String> values, {
    bool includeDraft = true,
  }) {
    final saved = includeDraft && _draft.cleared
        ? const <String, String>{}
        : _resolution.kycDetails;
    return {
      ...saved,
      'username': _field(
        saved,
        'username',
        fallback: widget.username ?? values['ownerName']!,
      ),
      'email': values['businessEmail']!,
      if (isValidKycMobile(values['businessPhone']!))
        'mobile': values['businessPhone']!,
      if (includeDraft) ..._draft.kycDetails,
    };
  }

  List<String> _changedFields(
    Map<String, String> values,
    Map<String, String> details,
  ) {
    final original = _registrationReviewFields(_savedRegistration);
    final current = _registrationReviewFields(values);
    return [
      for (final section in current.entries)
        for (final field in section.value.entries)
          if (field.value != original[section.key]?[field.key]) field.key,
      if (values['operatingAddress'] != _savedRegistration['operatingAddress'])
        'Operating address',
      if (_logo != null) 'Business logo',
      for (final kind in BusinessKycKind.registrationKinds)
        if (_draftDocumentNames.containsKey(kind)) kind.registrationLabel,
      if (!mapEquals(
        details,
        _verificationDetails(values, includeDraft: false),
      ))
        'Verification details',
    ];
  }

  Map<_RegistrationSection, Map<String, String>> _registrationReviewFields(
    Map<String, String> values,
  ) => {
    _RegistrationSection.business: {
      'Business ID': values['businessRegistrationId']!,
      'Legal business name': values['businessName']!,
      'Business category': values['category']!,
      'Business email address': values['businessEmail']!,
      'Business mobile number': values['businessPhone']!,
    },
    _RegistrationSection.owner: {
      'Owner / authorized representative name': values['ownerName']!,
      'Email address': values['ownerEmail']!,
      'Mobile number': values['ownerMobile']!,
      'Designation': values['designation']!,
    },
    _RegistrationSection.address: {
      'Registered business address': values['registeredAddress']!,
      'State': values['state']!,
      'City': values['city']!,
      'PIN / Postal code': values['postalCode']!,
    },
  };

  List<BusinessRegistrationReviewSection> _reviewSections(
    Map<String, String> values,
    ValueChanged<_RegistrationSection> onEdit,
  ) {
    final fields = _registrationReviewFields(values);
    fields[_RegistrationSection.business]!['Business logo'] = _logo?.name ?? '';
    fields[_RegistrationSection.kyc] = {
      for (final kind in BusinessKycKind.registrationKinds)
        kind.registrationLabel:
            _draftDocumentNames[kind] ??
            (_submittedDocument(kind) != null ? 'Previously submitted' : ''),
    };
    return [
      for (final section in _RegistrationSection.values)
        BusinessRegistrationReviewSection(
          title: section.title,
          details: fields[section]!.entries.where(
            (entry) => entry.value.isNotEmpty,
          ),
          onEdit: () => onEdit(section),
        ),
    ];
  }

  void _openSection(_RegistrationSection section, {bool showErrors = false}) {
    if (section == _activeSection || _saving || _attachmentBusy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      if (_activeSection case final previous?) {
        _reviewedSections.add(previous);
      } else {
        _returnToConfirmation = true;
      }
      _sectionWasComplete = _completedSections().contains(section);
      _activeSection = section;
    });
    if (showErrors) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _activeSection == section) _validateSection();
      });
    }
  }

  void _closeSection() {
    final section = _activeSection;
    if (section == null || _saving || _attachmentBusy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _reviewedSections.add(section);
      _activeSection = null;
      _returnToConfirmation = false;
    });
  }

  void _finishSection() {
    FocusScope.of(context).unfocus();
    final section = _activeSection;
    if (section == null || !_validateSection()) return;
    if (_returnsToSummary(section)) {
      _closeSection();
    } else {
      _openSection(_RegistrationSection.values[section.index + 1]);
    }
  }

  bool _returnsToSummary(_RegistrationSection section) =>
      _returnToConfirmation || section == _RegistrationSection.kyc;

  bool _validateSection() {
    final invalid = _sectionFormKeys[_activeSection]?.currentState
        ?.validateGranularly();
    if (invalid == null || invalid.isEmpty) return true;
    _revealAfterLayout(invalid.first.context);
    return false;
  }

  BusinessKycDocumentInfo? _submittedDocument(BusinessKycKind kind) =>
      _draft.cleared
      ? null
      : _resolution.kycDocuments[kind] ?? _draft.submittedDocuments[kind];

  void _revealAfterLayout(BuildContext target) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !target.mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          target,
          alignment: .12,
          duration: const Duration(milliseconds: 180),
        ),
      );
    });
  }

  void _scheduleSave() {
    if (!_hasChanges) setState(() => _hasChanges = true);
    _autosave.schedule(_registrationValues());
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: businessRegistrationTheme(Theme.of(context)),
    child: Builder(builder: _buildScreen),
  );

  Widget _buildScreen(BuildContext context) {
    final section = _activeSection;
    final busy = _saving || _attachmentBusy;
    return PopScope<BusinessWorkspaceResolution>(
      canPop: !_returnToConfirmation && !busy && !_hasChanges,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || busy) return;
        if (_returnToConfirmation) {
          _closeSection();
        } else if (_hasChanges) {
          unawaited(_returnHome());
        }
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: 52,
          titleSpacing: 6,
          leading: _returnToConfirmation
              ? BackButton(onPressed: _closeSection)
              : null,
          title: Text(
            switch (section) {
              _RegistrationSection.kyc => 'Verification (KYC)',
              _RegistrationSection.owner ||
              _RegistrationSection.address => section!.title,
              _RegistrationSection.business || null =>
                widget.editingProfile
                    ? 'Edit business details'
                    : _resolution.status == BusinessWorkspaceStatus.rejected
                    ? 'Update business registration'
                    : 'Business Registration',
            },
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: SafeArea(
          child: _draftReady
              ? _registrationBody(context, section, busy: busy)
              : _saving
              ? const FormSkeleton(label: 'Loading registration draft')
              : Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _error ?? 'Could not load your registration draft.',
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _loadDraft,
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _registrationBody(
    BuildContext context,
    _RegistrationSection? section, {
    required bool busy,
  }) {
    final completed = _completedSections();
    if (section != null) {
      if (_sectionWasComplete) {
        completed.add(section);
      } else {
        completed.remove(section);
      }
    }
    return Column(
      children: [
        Visibility(
          visible:
              section == null || MediaQuery.viewInsetsOf(context).bottom == 0,
          maintainState: true,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 652),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: _RegistrationStepper(
                  completed: completed,
                  active:
                      section ??
                      _RegistrationSection.values
                          .where((step) => !completed.contains(step))
                          .firstOrNull,
                  onSelect: busy ? null : _openSection,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => _registrationPage(
              context,
              section,
              confirmationHeight: (constraints.maxHeight - 32).clamp(
                0.0,
                double.infinity,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _registrationPage(
    BuildContext context,
    _RegistrationSection? section, {
    required double confirmationHeight,
  }) {
    return SingleChildScrollView(
      key: section == null
          ? const PageStorageKey('business-registration-confirmation')
          : ValueKey(section),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_resolution.message case final message?
                  when _resolution.status ==
                      BusinessWorkspaceStatus.rejected) ...[
                _feedback(message),
                const SizedBox(height: 8),
              ],
              if (section == null)
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: confirmationHeight),
                  child: _registrationConfirmation(context),
                )
              else
                _sectionEditor(context, section),
            ],
          ),
        ),
      ),
    );
  }

  Widget _registrationConfirmation(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: registrationTint,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Padding(
            padding: const EdgeInsets.all(11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.verified_user_outlined,
                  size: 17,
                  color: registrationInk,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.editingProfile
                        ? 'Subberry will verify your changes before your workspace is available again.'
                        : 'Your business stays unpublished until verification is complete.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: _registrationActions(),
        ),
      ],
    );
  }

  Widget _registrationActions() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Column(
        key: _declarationsKey,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _declaration(
            checked: _accurateDeclaration,
            label: 'I confirm that the information is accurate.',
            onChanged: (value) => setState(() => _accurateDeclaration = value),
          ),
          _declaration(
            checked: _termsAccepted,
            label: 'I accept the',
            policy: _RegistrationPolicy.terms,
            onChanged: (value) => setState(() => _termsAccepted = value),
          ),
          _declaration(
            checked: _privacyAccepted,
            label: 'I accept the',
            policy: _RegistrationPolicy.privacy,
            onChanged: (value) => setState(() => _privacyAccepted = value),
          ),
          if (_declarationsInvalid &&
              !(_accurateDeclaration && _termsAccepted && _privacyAccepted))
            _feedback('Confirm accuracy and accept both policies to continue.'),
        ],
      ),
      if (_error case final error?) _feedback(error),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: _saving || _attachmentBusy ? null : _preview,
        iconAlignment: IconAlignment.end,
        icon: _saving
            ? const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.arrow_forward_rounded, size: 18),
        label: const Text('Review Application'),
      ),
      if (!widget.editingProfile)
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            TextButton(
              onPressed: _saving || _attachmentBusy ? null : _returnHome,
              child: const Text('Save as Draft'),
            ),
            TextButton(
              onPressed: _saving || _attachmentBusy ? null : _clearDraft,
              child: const Text('Clear draft'),
            ),
          ],
        ),
    ],
  );

  Widget _sectionEditor(BuildContext context, _RegistrationSection section) {
    final theme = Theme.of(context);
    return Form(
      key: _sectionFormKeys[section],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (section != _RegistrationSection.kyc) ...[
            Text(
              section.description,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
          ],
          ...switch (section) {
            _RegistrationSection.business => [
              _textField(
                field: 'businessName',
                controller: _businessName,
                label: 'Legal business name',
              ),
              const SizedBox(height: 10),
              _textField(
                field: 'businessEmail',
                controller: _businessEmail,
                label: 'Business email address',
                keyboardType: TextInputType.emailAddress,
              ),
              const SizedBox(height: 10),
              _textField(
                field: 'businessPhone',
                controller: _businessPhone,
                label: 'Business mobile number',
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: ValueKey(_category),
                initialValue: _category,
                isExpanded: true,
                decoration: _decoration(
                  'Business category',
                  suffixIcon: _category == null
                      ? null
                      : IconButton(
                          tooltip: 'Clear category',
                          onPressed: _saving
                              ? null
                              : () {
                                  setState(() => _category = null);
                                  _scheduleSave();
                                },
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
                items: [
                  for (final category in businessCategories)
                    DropdownMenuItem(
                      value: category.name,
                      child: Text(category.name),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (value) {
                        setState(() => _category = value);
                        _scheduleSave();
                      },
              ),
              const SizedBox(height: 14),
              _logoPicker(context),
            ],
            _RegistrationSection.owner => [
              _textField(
                field: 'ownerName',
                controller: _ownerName,
                label: 'Owner / authorized representative name',
              ),
              const SizedBox(height: 10),
              _textField(
                field: 'ownerEmail',
                controller: _ownerEmail,
                label: 'Email address',
                keyboardType: TextInputType.emailAddress,
              ),
              const SizedBox(height: 10),
              _textField(
                field: 'ownerMobile',
                controller: _ownerMobile,
                label: 'Mobile number',
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _designation,
                isExpanded: true,
                decoration: _decoration('Designation'),
                items:
                    const [
                          'Owner',
                          'Partner',
                          'Director',
                          'Authorized Representative',
                        ]
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(value),
                          ),
                        )
                        .toList(),
                onChanged: _saving
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() => _designation = value);
                        _scheduleSave();
                      },
              ),
            ],
            _RegistrationSection.address => [
              _textField(
                field: 'registeredAddress',
                controller: _registeredAddress,
                label: 'Registered business address',
                maxLines: 2,
              ),
              const SizedBox(height: 10),
              _textField(field: 'state', controller: _state, label: 'State'),
              const SizedBox(height: 10),
              _textField(field: 'city', controller: _city, label: 'City'),
              const SizedBox(height: 10),
              _textField(
                field: 'postalCode',
                controller: _postalCode,
                label: 'PIN / Postal code',
              ),
            ],
            _RegistrationSection.kyc => [
              Text(
                'PDF, JPG, JPEG, or PNG. Maximum 4 MB per document.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              for (final kind in BusinessKycKind.registrationKinds)
                _documentRow(context, kind),
            ],
          },
          if (_error case final error?) _feedback(error),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving || _attachmentBusy ? null : _finishSection,
            child: Text(_returnsToSummary(section) ? 'Done' : 'Next'),
          ),
        ],
      ),
    );
  }

  Widget _declaration({
    required bool checked,
    required String label,
    required ValueChanged<bool> onChanged,
    _RegistrationPolicy? policy,
  }) {
    final fullLabel = policy == null ? label : '$label ${policy.title}.';
    return Row(
      children: [
        SizedBox.square(
          dimension: 40,
          child: Checkbox(
            value: checked,
            semanticLabel: fullLabel,
            onChanged: _saving ? null : (value) => onChanged(value ?? false),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(5),
            ),
          ),
        ),
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              InkWell(
                onTap: _saving ? null : () => onChanged(!checked),
                excludeFromSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Text(label, style: const TextStyle(fontSize: 13)),
                ),
              ),
              if (policy != null)
                Semantics(
                  link: true,
                  child: InkWell(
                    onTap: () => _openPolicy(policy),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      child: Text(
                        '${policy.title}.',
                        style: const TextStyle(
                          fontSize: 13,
                          color: registrationInk,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openPolicy(_RegistrationPolicy policy) async {
    final uri = Uri.tryParse(policy.url.trim());
    String message = 'The ${policy.title} link is not available yet.';
    if (uri != null && uri.scheme == 'https' && uri.host.isNotEmpty) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
      } catch (_) {
        // Browser launch failures use the same feedback as a rejected URL.
      }
      message = 'Could not open ${policy.title}. Please try again.';
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  InputDecoration _decoration(
    String label, {
    Widget? suffixIcon,
  }) => InputDecoration(
    labelText: label,
    labelStyle: const TextStyle(fontSize: 14),
    isDense: true,
    // Size the outlined box independently of the helper and validation text.
    // Leave room for two lines of address text as the text scale increases.
    prefixIconConstraints: BoxConstraints(
      minHeight: 28 + 3 * MediaQuery.textScalerOf(context).scale(16),
      minWidth: 14,
    ),
    prefixIcon: const SizedBox.shrink(),
    suffixIcon: suffixIcon,
  );

  Widget _feedback(String message) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );

  Widget _textField({
    required String field,
    required TextEditingController controller,
    required String label,
    int maxLines = 1,
    TextInputType? keyboardType,
  }) => TextFormField(
    controller: controller,
    enabled: !_saving,
    maxLines: maxLines,
    onChanged: (_) => _scheduleSave(),

    keyboardType: keyboardType,
    textInputAction: maxLines > 1
        ? TextInputAction.newline
        : switch (field) {
            'businessPhone' ||
            'ownerMobile' ||
            'postalCode' => TextInputAction.done,
            _ => TextInputAction.next,
          },
    textCapitalization: switch (field) {
      'businessEmail' ||
      'ownerEmail' ||
      'businessPhone' ||
      'ownerMobile' => TextCapitalization.none,
      _ => TextCapitalization.words,
    },
    validator: (value) => validateBusinessRegistrationField(field, value),
    decoration: _decoration(label)
        .copyWith(helperText: field == 'businessName' ? 'Required' : null),
  );

  Future<void> _pickLogo() async {
    if (_saving || _attachmentBusy) return;
    setState(() {
      _attachmentBusy = true;
      _logoError = null;
    });
    try {
      final file = await widget.pickLogo();
      if (file == null || !mounted) return;
      if (await file.length() > BusinessLogo.maxBytes) {
        throw const FormatException('Logo images must be 2 MB or smaller.');
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      await widget.onSaveAttachment?.call('logo', file.name, bytes);
      if (!mounted) return;
      setState(() => _logo = BusinessLogo(name: file.name, bytes: bytes));
    } on FormatException catch (error) {
      if (mounted) setState(() => _logoError = error.message);
    } catch (error) {
      if (mounted) {
        setState(
          () => _logoError = error is AccountException
              ? error.message
              : 'Could not read this logo image.',
        );
      }
    } finally {
      if (mounted) setState(() => _attachmentBusy = false);
    }
  }

  Widget _logoPicker(BuildContext context) {
    final currentUrl = _field(_resolution.business, 'imageUrl');
    final logo = _logo;
    const placeholder = Icon(Icons.image_outlined, color: registrationInk);
    return _attachmentRow(
      context,
      title: 'Business logo',
      description:
          logo?.name ??
          (currentUrl.isEmpty
              ? 'JPG, JPEG, or PNG · up to 2 MB'
              : 'Current logo'),
      error: _logoError,
      uploadLabel: logo == null && currentUrl.isEmpty
          ? 'Choose logo image'
          : 'Change logo image',
      replacing: logo != null || currentUrl.isNotEmpty,
      onUpload: _pickLogo,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 42,
          height: 42,
          color: registrationTint,
          child: logo != null
              ? Image.memory(
                  logo.bytes,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => placeholder,
                )
              : currentUrl.isNotEmpty
              ? Image.network(
                  currentUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => placeholder,
                )
              : placeholder,
        ),
      ),
    );
  }

  Future<void> _updateDocument(
    BusinessKycKind kind, {
    bool remove = false,
  }) async {
    if (_saving || _attachmentBusy) return;
    setState(() {
      _attachmentBusy = true;
      _documentErrors.remove(kind);
    });
    try {
      if (remove) {
        await widget.onRemoveAttachment?.call(kind.key);
        if (mounted) {
          setState(() {
            _draftDocumentNames.remove(kind);
            _uploadedPdfs.remove(kind);
          });
        }
        return;
      }
      final file = await widget.pickDocument();
      if (file == null || !mounted) return;
      if (await file.length() > BusinessKycDocument.maxBytes) {
        throw const FormatException('Each document must be 4 MB or smaller.');
      }
      final document = BusinessKycDocument(
        name: file.name,
        bytes: await file.readAsBytes(),
      );
      if (!mounted) return;
      await widget.onSaveAttachment?.call(
        kind.key,
        document.name,
        document.bytes,
      );
      if (mounted) {
        setState(() {
          _draftDocumentNames[kind] = document.name;
          if (document.name.toLowerCase().endsWith('.pdf')) {
            _uploadedPdfs[kind] = document;
          } else {
            _uploadedPdfs.remove(kind);
          }
          _documentReplacements.remove(kind);
        });
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _documentErrors[kind] = error.message);
    } catch (error) {
      if (mounted) {
        setState(
          () => _documentErrors[kind] = error is AccountException
              ? error.message
              : remove
              ? 'Could not remove this file. Try again.'
              : 'Could not save this file. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _attachmentBusy = false);
    }
  }

  Future<void> _viewDocument(
    BusinessKycKind kind, {
    required bool draft,
  }) async {
    if (_saving || _attachmentBusy) return;
    setState(() {
      _attachmentBusy = true;
      _documentErrors.remove(kind);
    });
    try {
      final Uint8List bytes;
      if (draft) {
        final document =
            _uploadedPdfs[kind] ?? await widget.onLoadDraftDocument!.call(kind);
        bytes = document.bytes;
      } else {
        final uri = await widget.onViewDocument!.call(kind);
        if (_submittedDocument(kind)?.contentType != 'application/pdf') {
          if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
            throw const AccountException(
              'Could not open the submitted document.',
            );
          }
          return;
        }
        final data = await NetworkAssetBundle(uri).load('');
        bytes = Uint8List.sublistView(data);
      }
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              BusinessPdfPreview(title: kind.registrationLabel, bytes: bytes),
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(
          () => _documentErrors[kind] = error is AccountException
              ? error.message
              : 'Could not open this document. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _attachmentBusy = false);
    }
  }

  Widget _documentRow(BuildContext context, BusinessKycKind kind) {
    final draftName = _draftDocumentNames[kind];
    final existing = _submittedDocument(kind);
    final disabled = _saving || _attachmentBusy;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _attachmentRow(
        context,
        title: kind.registrationLabel,
        description:
            draftName ??
            (existing == null
                ? kind.registrationHint
                : 'Previously submitted · ${existing.formatLabel} · ${existing.sizeLabel}'),
        error: _documentErrors[kind],
        note: _documentReplacements.contains(kind)
            ? 'Choose a supported format to replace this saved file.'
            : null,
        uploadLabel:
            '${draftName == null && existing == null ? 'Upload' : 'Replace'} ${kind.registrationLabel}',
        replacing: draftName != null || existing != null,
        onUpload: () => _updateDocument(kind),
        actions: [
          if ((draftName?.toLowerCase().endsWith('.pdf') == true &&
                  (_uploadedPdfs.containsKey(kind) ||
                      widget.onLoadDraftDocument != null)) ||
              (draftName == null &&
                  existing != null &&
                  widget.onViewDocument != null))
            TextButton(
              onPressed: disabled
                  ? null
                  : () => _viewDocument(kind, draft: draftName != null),
              child: Text(
                draftName != null || existing?.contentType == 'application/pdf'
                    ? 'Preview'
                    : 'View',
                semanticsLabel: 'Open ${kind.registrationLabel}',
              ),
            ),
          if (draftName != null)
            TextButton(
              onPressed: disabled
                  ? null
                  : () => _updateDocument(kind, remove: true),
              child: Text(
                'Remove',
                semanticsLabel: 'Remove ${kind.registrationLabel}',
              ),
            ),
        ],
      ),
    );
  }

  Widget _attachmentRow(
    BuildContext context, {
    required String title,
    required String description,
    required String uploadLabel,
    required bool replacing,
    required VoidCallback onUpload,
    Widget? leading,
    String? error,
    String? note,
    List<Widget> actions = const [],
  }) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      decoration: BoxDecoration(
        color: registrationBackground,
        border: Border.all(color: registrationBorder),
        borderRadius: BorderRadius.circular(9),
      ),
      padding: const EdgeInsets.fromLTRB(10, 4, 7, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (leading != null) ...[leading, const SizedBox(width: 10)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 2,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: uploadLabel,
                excludeFromSemantics: true,
                child: OutlinedButton(
                  onPressed: _saving || _attachmentBusy ? null : onUpload,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: Text(
                    replacing ? 'Replace' : 'Upload',
                    semanticsLabel: uploadLabel,
                  ),
                ),
              ),
            ],
          ),
          if (note != null) Text(note, style: textTheme.bodySmall),
          if (error != null) _feedback(error),
          if (actions.isNotEmpty) Wrap(children: actions),
        ],
      ),
    );
  }
}

class _RegistrationStepper extends StatelessWidget {
  const _RegistrationStepper({
    required this.completed,
    required this.active,
    required this.onSelect,
  });

  static const _steps = _RegistrationSection.values;
  static const _iconSlotHeight = 44.0;
  static const _markerDiameter = 36.0;

  final Set<_RegistrationSection> completed;
  final _RegistrationSection? active;
  final ValueChanged<_RegistrationSection>? onSelect;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 320);
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          children: [
            Text(
              'Application progress',
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            Semantics(
              liveRegion: true,
              child: Text(
                '${completed.length} of ${_steps.length} completed',
                style: textTheme.bodySmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            const lineHeight = 3.0;
            final inset = constraints.maxWidth / (_steps.length * 2);
            return Stack(
              children: [
                PositionedDirectional(
                  start: inset,
                  end: inset,
                  top: (_iconSlotHeight - lineHeight) / 2,
                  height: lineHeight,
                  child: ExcludeSemantics(
                    child: Row(
                      children: [
                        for (var i = 0; i < _steps.length - 1; i++)
                          Expanded(
                            child: _RegistrationConnector(
                              key: ValueKey(
                                'registration-connector-${_steps[i].name}',
                              ),
                              startComplete: completed.contains(_steps[i]),
                              endComplete: completed.contains(_steps[i + 1]),
                              duration: duration,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final step in _steps)
                      Expanded(
                        child: _RegistrationStep(
                          section: step,
                          active: step == active,
                          completed: completed.contains(step),
                          duration: duration,
                          onTap: onSelect == null
                              ? null
                              : () => onSelect!(step),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _RegistrationConnector extends StatelessWidget {
  const _RegistrationConnector({
    super.key,
    required this.startComplete,
    required this.endComplete,
    required this.duration,
  });

  final bool startComplete;
  final bool endComplete;
  final Duration duration;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: _RegistrationStepper._markerDiameter / 2 + 3,
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: ColoredBox(
        color: registrationBorder,
        child: LayoutBuilder(
          builder: (context, constraints) => Stack(
            fit: StackFit.expand,
            children: [
              for (final (complete, alignment) in [
                (startComplete, AlignmentDirectional.centerStart),
                (endComplete, AlignmentDirectional.centerEnd),
              ])
                Align(
                  alignment: alignment,
                  child: AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeInOutCubic,
                    width: complete ? constraints.maxWidth / 2 : 0,
                    height: constraints.maxHeight,
                    color: registrationInk,
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _RegistrationStep extends StatelessWidget {
  const _RegistrationStep({
    required this.section,
    required this.active,
    required this.completed,
    required this.duration,
    required this.onTap,
  });

  final _RegistrationSection section;
  final bool active;
  final bool completed;
  final Duration duration;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final background = active
        ? registrationAccent
        : completed
        ? registrationInk
        : registrationPending;
    final foreground = completed && !active ? Colors.white : registrationInk;
    return Semantics(
      key: ValueKey('registration-step-${section.name}'),
      label: section.label,
      value: completed
          ? 'Completed'
          : active
          ? 'Current step'
          : 'Pending',
      button: true,
      selected: active,
      enabled: onTap != null,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Column(
              children: [
                SizedBox(
                  height: _RegistrationStepper._iconSlotHeight,
                  child: Center(
                    child: AnimatedContainer(
                      width: _RegistrationStepper._markerDiameter,
                      height: _RegistrationStepper._markerDiameter,
                      duration: duration,
                      curve: Curves.easeInOutCubic,
                      decoration: BoxDecoration(
                        color: background,
                        shape: BoxShape.circle,
                      ),
                      child: AnimatedSwitcher(
                        duration: duration,
                        child: Icon(
                          completed ? Icons.check_rounded : section.icon,
                          key: ValueKey(completed),
                          color: foreground,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 1, 4, 5),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      section.label,
                      maxLines: 1,
                      style: TextStyle(
                        color: active || completed
                            ? registrationInk
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 11,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
