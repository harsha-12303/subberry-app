import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';

import '../../accounts.dart';
import '../../business_firebase.dart';
import '../models/business_access.dart';
import '../models/business_application.dart';
import '../models/business_kyc.dart';
import '../models/business_logo.dart';

class BusinessSignInException extends AccountException {
  const BusinessSignInException()
    : super('Could not verify your business sign-in.');
}

class BusinessRegistrationDraft {
  const BusinessRegistrationDraft({
    this.exists = false,
    this.cleared = false,
    this.registration = const {},
    this.kycDetails = const {},
    this.documentNames = const {},
    this.submittedDocuments = const {},
    this.pdfReplacements = const {},
    this.logo,
  });

  final bool exists;
  final bool cleared;
  final Map<String, String> registration;
  final Map<String, String> kycDetails;
  final Map<BusinessKycKind, String> documentNames;
  final Map<BusinessKycKind, BusinessKycDocumentInfo> submittedDocuments;
  final Set<BusinessKycKind> pdfReplacements;
  final BusinessLogo? logo;
}

typedef BusinessBankReview = ({
  String businessId,
  String businessName,
  String reference,
});

typedef BusinessBankAccount = ({
  String accountHolderName,
  String bankName,
  String accountNumber,
  String ifsc,
  String? upiId,
});

typedef BusinessBankAccountSummary = ({
  String accountHolderName,
  String bankName,
  String accountNumberLast4,
  String ifsc,
  String upiId,
});

class BusinessApplications {
  const BusinessApplications(this.connection);

  final BusinessFirebase connection;

  Future<
    ({
      BusinessAccess access,
      BusinessWorkspaceResolution workspace,
      bool? hasDraft,
    })
  >
  resolve({bool summaryOnly = true}) async {
    final response = await _call('resolveBusinessWorkspace', {
      if (summaryOnly) 'summaryOnly': true,
    });
    final workspace = BusinessWorkspaceResolution.fromCallableResponse(
      response,
    );
    final data = Map<String, dynamic>.from(response as Map);
    final draft = data['hasDraft'];
    final hasDraft = draft is bool ? draft : null;
    if (workspace.status != BusinessWorkspaceStatus.approved) {
      return (
        access: const BusinessAccess.none(),
        workspace: workspace,
        hasDraft: hasDraft,
      );
    }
    final user = connection.auth.currentUser!;
    final expected = BusinessAccess.fromClaims(data);
    bool matchesWorkspace(BusinessAccess access) =>
        access.canAccessBusiness &&
        access.businessId == workspace.businessId &&
        (expected.role == null || access.role == expected.role);

    // A returning user's token usually already has the server-confirmed role.
    // Refresh for new approvals, changed roles, and older callable versions.
    if (expected.canAccessBusiness) {
      final token = await user.getIdTokenResult();
      final access = BusinessAccess.fromClaims(token.claims ?? {});
      if (matchesWorkspace(access)) {
        return (access: access, workspace: workspace, hasDraft: null);
      }
    }
    final token = await user.getIdTokenResult(true);
    final access = BusinessAccess.fromClaims(token.claims ?? {});
    if (!matchesWorkspace(access)) {
      throw const AccountException(
        'Could not refresh approved business access.',
      );
    }
    return (access: access, workspace: workspace, hasDraft: null);
  }

  Future<BusinessRegistrationDraft> loadDraft({bool files = false}) async {
    final result = await _call('loadBusinessRegistrationDraft', {
      'files': files,
      if (files) 'documentMetadataOnly': true,
    }) as Map;
    final attachments = result['attachments'] as Map? ?? {};
    final draftNames = result['draftDocumentNames'] as Map? ?? {};
    final submitted = result['submittedDocuments'] as List? ?? [];
    final logo = attachments['logo'] as Map?;
    final replacements = result['pdfReplacements'];
    final pdfReplacements = <BusinessKycKind>{
      if (replacements is List)
        for (final kind in BusinessKycKind.registrationKinds)
          if (replacements.contains(kind.key)) kind,
    };
    return BusinessRegistrationDraft(
      exists: result['exists'] == true,
      cleared: result['cleared'] == true,
      registration: Map<String, String>.from(
        result['registration'] as Map? ?? {},
      ),
      kycDetails: Map<String, String>.from(result['kycDetails'] as Map? ?? {}),
      documentNames: {
        for (final kind in BusinessKycKind.registrationKinds)
          if (draftNames[kind.key] case final String name) kind: name,
      },
      submittedDocuments: {
        for (final kind in BusinessKycKind.registrationKinds)
          for (final entry in submitted)
            if (entry
                case {
                  'kind': final String key,
                  'contentType': final String type,
                  'size': final num size,
                }
                when key == kind.key)
              kind: BusinessKycDocumentInfo(
                contentType: type,
                sizeBytes: size.toInt(),
              ),
      },
      pdfReplacements: pdfReplacements,
      logo: logo == null
          ? null
          : BusinessLogo(
              name: logo['name'] as String,
              bytes: base64Decode(logo['bytes'] as String),
            ),
    );
  }

  Future<void> saveDetails(
    Map<String, String> details, {
    required bool kyc,
  }) async {
    await _call('saveBusinessRegistrationDraft', {
      kyc ? 'kycDetails' : 'registration': details,
    });
  }

  Future<void> saveAttachment(String kind, String name, List<int> bytes) async {
    await _call('saveBusinessRegistrationDraft', {
      'attachment': {'kind': kind, 'name': name, 'bytes': base64Encode(bytes)},
    });
  }

  Future<void> removeAttachment(String kind) async {
    await _call('saveBusinessRegistrationDraft', {'removeAttachment': kind});
  }

  Future<BusinessKycDocument> loadDraftDocument(BusinessKycKind kind) async {
    final result =
        await _call('loadBusinessRegistrationDraft', {'files': true}) as Map;
    final attachment = (result['attachments'] as Map?)?[kind.key];
    if (attachment case {
      'name': final String name,
      'bytes': final String bytes,
    }) {
      return BusinessKycDocument(name: name, bytes: base64Decode(bytes));
    }
    throw const AccountException('This draft document could not be opened.');
  }

  Future<void> clearDraft() async {
    final result = await _call('saveBusinessRegistrationDraft', {
      'clearDraft': true,
    });
    if (result is! Map || result['cleared'] != true) {
      throw const AccountException('Could not clear the saved draft.');
    }
  }

  Future<BusinessWorkspaceResolution> submit(
    Map<String, String> registration,
    Set<BusinessKycKind> draftDocumentKinds,
    Map<String, String> kycDetails,
    BusinessLogo? logo, {
    bool profileUpdate = false,
    bool resumeWithdrawn = false,
    String? registrationRevision,
  }) async => BusinessWorkspaceResolution.fromCallableResponse(
    await _call('registerBusinessApplication', {
      ...registration,
      'kycDetails': kycDetails,
      'draftKycDocumentKinds': [
        for (final kind in draftDocumentKinds) kind.key,
      ],
      if (logo != null)
        'logo': {'name': logo.name, 'bytes': base64Encode(logo.bytes)},
      if (profileUpdate) 'profileUpdate': true,
      if (resumeWithdrawn) 'resumeWithdrawn': true,
      'registrationRevision': ?registrationRevision,
    }),
  );

  Future<BusinessWorkspaceResolution> withdraw({
    required String businessId,
    String? registrationRevision,
  }) async => BusinessWorkspaceResolution.fromCallableResponse(
    await _call('withdrawBusinessApplication', {
      'businessId': businessId,
      'registrationRevision': ?registrationRevision,
    }),
  );

  Future<List<BusinessApplication>> listForReview() async {
    final response = await _call('listBusinessApplications');
    final applications = response is Map ? response['applications'] : null;
    if (applications is! List) {
      throw const AccountException('Could not load the business applications.');
    }
    return applications.map(BusinessApplication.fromCallableData).toList();
  }

  Future<void> reviewApplication(
    BusinessApplication application,
    String decision,
    String? reason,
  ) async {
    await _call('reviewBusinessApplication', {
      'businessId': application.businessId,
      'decision': decision,
      'reason': ?reason,
      'registrationRevision': ?application.registrationRevision,
      'profileEditRevision': ?application.profileEditRevision,
    });
  }

  Future<BusinessBankAccountSummary?> loadOwnBankAccount(
    String businessId,
  ) async {
    final result = await _call('loadOwnBusinessBankAccount', {
      'businessId': businessId,
    }, 'bank_verification') as Map;
    final account = result['accountSummary'] as Map?;
    if (account == null) return null;
    return (
      accountHolderName: account['accountHolderName'] as String? ?? '',
      bankName: account['bankName'] as String? ?? '',
      accountNumberLast4: account['accountNumberLast4'] as String? ?? '',
      ifsc: account['ifsc'] as String? ?? '',
      upiId: account['upiId'] as String? ?? '',
    );
  }

  Future<void> verifyBankAccount({
    required String businessId,
    required String accountHolderName,
    required String bankName,
    required String accountNumber,
    required String confirmAccountNumber,
    required String ifsc,
    required String upiId,
  }) async {
    await _call('verifyBusinessBankAccount', {
      'businessId': businessId,
      'accountHolderName': accountHolderName,
      'bankName': bankName,
      'accountNumber': accountNumber,
      'confirmAccountNumber': confirmAccountNumber,
      'ifsc': ifsc,
      'upiId': upiId,
    }, 'bank_verification');
  }

  Future<List<BusinessBankReview>> listBankReviews() async {
    final result = await _call(
      'listBusinessBankReviews',
      const {},
      'bank_verification',
    ) as Map;
    return [
      for (final record in result['requests'] as List)
        (
          businessId: record['businessId'] as String,
          businessName: record['businessName'] as String,
          reference: record['reference'] as String,
        ),
    ];
  }

  Future<BusinessBankAccount> loadBankReview(BusinessBankReview review) async {
    final result = await _call('loadBusinessBankReview', {
      'businessId': review.businessId,
      'reference': review.reference,
    }, 'bank_verification') as Map;
    final account = result['account'] as Map;
    return (
      accountHolderName: account['accountHolderName'] as String,
      bankName: account['bankName'] as String,
      accountNumber: account['accountNumber'] as String,
      ifsc: account['ifsc'] as String,
      upiId: account['upiId'] as String?,
    );
  }

  Future<void> reviewBankAccount(
    BusinessBankReview review, {
    required String decision,
    required String remarks,
  }) async {
    await _call('reviewBusinessBankAccount', {
      'businessId': review.businessId,
      'reference': review.reference,
      'decision': decision,
      'remarks': remarks,
    }, 'bank_verification');
  }

  Future<Uri> viewDocument(
    String businessId,
    BusinessKycKind kind, {
    String? profileEditRevision,
  }) async {
    final response = await _call('viewBusinessKycDocument', {
      'businessId': businessId,
      'kind': kind.key,
      'profileEditRevision': ?profileEditRevision,
    });
    final url = response is Map ? response['url'] : null;
    final uri = url is String ? Uri.tryParse(url) : null;
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const AccountException('Could not open this document.');
    }
    return uri;
  }

  Future<Object?> _call(
    String name, [
    Map<String, Object?> data = const {},
    String feature = 'business_registration',
  ]) async {
    try {
      return await connection.diagnostics.trace(
        feature: feature,
        layer: 'functions_client',
        operation: name,
        action: (traceId) async =>
            (await connection.functions.httpsCallable(name).call({
              ...data,
              'traceId': traceId,
            })).data,
      );
    } on FirebaseFunctionsException catch (error) {
      if (error.code == 'unauthenticated') {
        throw const BusinessSignInException();
      }
      if (name == 'resolveBusinessWorkspace' &&
          error.code == 'permission-denied' &&
          (error.message == null || error.message == 'PERMISSION_DENIED')) {
        throw const AccountException(
          'The business workspace is temporarily unavailable. Try again later.',
        );
      }
      throw AccountException(
        error.message ?? 'Could not complete the business request.',
      );
    }
  }
}
