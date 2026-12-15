import 'business_kyc.dart';

enum BusinessRole { owner, admin, manager, staff }

enum BusinessWorkspaceStatus {
  approved,
  registrationRequired,
  pending,
  correctionsRequested,
  rejected,
  suspended,
  authorizationRepairRequired,
}

class BusinessWorkspaceResolution {
  const BusinessWorkspaceResolution({
    required this.status,
    this.businessId,
    this.business = const {},
    this.message,
    this.registrationPan,
    this.registrationRevision,
    this.profileEditStatus,
    this.previousBankRevision,
    this.withdrawn = false,
    this.kycDetails = const {},
    this.kycDocuments = const {},
  });

  final BusinessWorkspaceStatus status;
  final String? businessId;
  final Map<String, dynamic> business;
  final String? message;
  final String? registrationPan;
  final String? registrationRevision;
  final String? profileEditStatus;
  final String? previousBankRevision;

  bool get isLegacyProfileEdit => profileEditStatus == 'legacy_pending';
  final bool withdrawn;

  /// Private KYC form values returned only for the approved business owner.
  /// This intentionally excludes document files.
  final Map<String, String> kycDetails;
  final Map<BusinessKycKind, BusinessKycDocumentInfo> kycDocuments;

  bool get isTrustedBusinessAccount =>
      businessId != null &&
      businessId!.trim().isNotEmpty &&
      switch (status) {
        BusinessWorkspaceStatus.approved ||
        BusinessWorkspaceStatus.pending ||
        BusinessWorkspaceStatus.correctionsRequested ||
        BusinessWorkspaceStatus.rejected ||
        BusinessWorkspaceStatus.suspended => true,
        _ => false,
      };

  factory BusinessWorkspaceResolution.fromCallableResponse(Object? value) {
    if (value is! Map) {
      throw const FormatException(
        'The business workspace response was invalid.',
      );
    }
    final response = Map<String, dynamic>.from(value);
    final status = switch (response['status']) {
      'approved' => BusinessWorkspaceStatus.approved,
      'registration_required' => BusinessWorkspaceStatus.registrationRequired,
      'pending' => BusinessWorkspaceStatus.pending,
      'corrections_requested' => BusinessWorkspaceStatus.correctionsRequested,
      'rejected' => BusinessWorkspaceStatus.rejected,
      'suspended' => BusinessWorkspaceStatus.suspended,
      'authorization_repair_required' =>
        BusinessWorkspaceStatus.authorizationRepairRequired,
      _ => throw const FormatException(
        'The business workspace response had an unknown status.',
      ),
    };
    final businessValue = response['business'];
    if (businessValue != null && businessValue is! Map) {
      throw const FormatException(
        'The business details in the workspace response were invalid.',
      );
    }
    final business = businessValue is Map
        ? Map<String, dynamic>.from(businessValue)
        : const <String, dynamic>{};
    final businessIdValue = response['businessId'];
    if (businessIdValue != null && businessIdValue is! String) {
      throw const FormatException(
        'The business ID in the workspace response was invalid.',
      );
    }
    final businessId = businessIdValue is String ? businessIdValue : null;
    final messageValue = response['message'];
    final registrationPan = response['registrationPan'];
    final registrationRevision = response['registrationRevision'];
    final kycDetailsValue = response['kycDetails'];
    if (kycDetailsValue != null && kycDetailsValue is! Map) {
      throw const FormatException(
        'The saved KYC details in the workspace response were invalid.',
      );
    }
    const supportedKycFields = {
      'username',
      'email',
      'mobile',
      'line1',
      'line2',
      'city',
      'state',
      'pincode',
      'bankName',
      'accountNumber',
      'ifsc',
      'merchantId',
      'upiId',
    };
    final kycDetails = <String, String>{
      if (status == BusinessWorkspaceStatus.approved && kycDetailsValue is Map)
        for (final entry in kycDetailsValue.entries)
          if (entry.key is String &&
              supportedKycFields.contains(entry.key) &&
              entry.value is String)
            entry.key: entry.value,
    };
    final kycDocumentsValue = response['kycDocuments'];
    if (kycDocumentsValue != null && kycDocumentsValue is! List) {
      throw const FormatException(
        'The saved KYC documents in the workspace response were invalid.',
      );
    }
    final kycDocuments = <BusinessKycKind, BusinessKycDocumentInfo>{
      if (status == BusinessWorkspaceStatus.approved &&
          kycDocumentsValue is List)
        for (final record in kycDocumentsValue)
          if (record is Map &&
              record['kind'] is String &&
              record['contentType'] is String &&
              record['size'] is num &&
              record['size'] >= 0)
            for (final kind in BusinessKycKind.values)
              if (kind.key == record['kind'])
                kind: BusinessKycDocumentInfo(
                  contentType: record['contentType'] as String,
                  sizeBytes: (record['size'] as num).toInt(),
                ),
    };
    return BusinessWorkspaceResolution(
      status: status,
      businessId: businessId,
      business: business,
      message: messageValue is String ? messageValue : null,
      registrationRevision: registrationRevision is String
          ? registrationRevision
          : null,
      profileEditStatus: response['profileEditStatus'] as String?,
      previousBankRevision: response['previousBankRevision'] as String?,
      withdrawn:
          status == BusinessWorkspaceStatus.registrationRequired &&
          response['withdrawn'] == true,
      registrationPan:
          status == BusinessWorkspaceStatus.approved &&
              registrationPan is String
          ? registrationPan
          : null,
      kycDetails: kycDetails,
      kycDocuments: kycDocuments,
    );
  }
}

class BusinessAccess {
  const BusinessAccess._({this.businessId, this.role});

  const BusinessAccess.none() : this._();

  final String? businessId;
  final BusinessRole? role;

  bool get canAccessBusiness =>
      businessId != null && businessId!.isNotEmpty && role != null;

  String get roleLabel => switch (role) {
    BusinessRole.owner => 'Business owner',
    BusinessRole.admin => 'Business admin',
    BusinessRole.manager => 'Manager',
    BusinessRole.staff => 'Staff',
    null => 'Customer',
  };

  factory BusinessAccess.fromClaims(Map<String, dynamic> claims) {
    final businessId = claims['businessId'];
    final roleName = claims['businessRole'];
    if (businessId is! String || businessId.trim().isEmpty) {
      return const BusinessAccess.none();
    }

    final role = switch (roleName) {
      'owner' => BusinessRole.owner,
      'admin' => BusinessRole.admin,
      'manager' => BusinessRole.manager,
      'staff' => BusinessRole.staff,
      _ => null,
    };
    if (role == null) return const BusinessAccess.none();

    return BusinessAccess._(businessId: businessId.trim(), role: role);
  }
}
