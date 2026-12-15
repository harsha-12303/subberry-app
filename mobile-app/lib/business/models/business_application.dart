import 'business_kyc.dart';

class BusinessApplication {
  const BusinessApplication({
    required this.businessId,
    required this.name,
    required this.category,
    this.about = '',
    this.contactEmail = '',
    this.ownerEmail = '',
    this.phone = '',
    this.address = '',
    this.ownerName = '',
    this.registeredAddress = '',
    this.gstin = '',
    this.pan = '',
    this.kycDetails = const {},
    this.imageUrl = '',
    this.createdAt,
    this.registrationRevision,
    this.isProfileEdit = false,
    this.profileEditRevision,
    this.kycDocuments = const [],
  });

  final String businessId;
  final String name;
  final String category;
  final String about;
  final String contactEmail;
  final String ownerEmail;
  final String phone;
  final String address;
  final String ownerName;
  final String registeredAddress;
  final String gstin;
  final String pan;
  final Map<String, String> kycDetails;
  final String imageUrl;
  final DateTime? createdAt;
  final String? registrationRevision;
  final bool isProfileEdit;
  final String? profileEditRevision;
  final List<BusinessKycKind> kycDocuments;

  factory BusinessApplication.fromCallableData(Object? value) {
    if (value is! Map) {
      throw const FormatException('A business application was invalid.');
    }
    final data = Map<String, dynamic>.from(value);
    final businessId = data['businessId'];
    final name = data['name'];
    final category = data['category'];
    if (businessId is! String ||
        businessId.trim().isEmpty ||
        name is! String ||
        category is! String) {
      throw const FormatException(
        'A business application was missing its ID, name, or category.',
      );
    }
    final pan = data['pan'];
    if (pan != null && pan is! String) {
      throw const FormatException('The business PAN was invalid.');
    }
    final kycDetailsValue = data['kycDetails'];
    if (kycDetailsValue != null && kycDetailsValue is! Map) {
      throw const FormatException('The submitted KYC details were invalid.');
    }
    final kycDetails = <String, String>{};
    if (kycDetailsValue is Map) {
      for (final entry in kycDetailsValue.entries) {
        if (entry.key is! String || entry.value is! String) {
          throw const FormatException(
            'The submitted KYC details were invalid.',
          );
        }
        kycDetails[entry.key as String] = entry.value as String;
      }
    }
    final createdAtValue = data['createdAt'];
    final createdAt = createdAtValue is String
        ? DateTime.tryParse(createdAtValue)
        : null;
    final kycDocumentsValue = data['kycDocuments'];
    if (kycDocumentsValue != null && kycDocumentsValue is! List) {
      throw const FormatException(
        'The uploaded business documents were invalid.',
      );
    }
    final kycDocumentKeys = kycDocumentsValue is List
        ? kycDocumentsValue.whereType<String>().toSet()
        : <String>{};

    return BusinessApplication(
      businessId: businessId,
      name: name,
      category: category,
      about: _optionalString(data, 'about'),
      contactEmail: _optionalString(data, 'contactEmail'),
      ownerEmail: _optionalString(data, 'ownerEmail'),
      phone: _optionalString(data, 'phone'),
      address: _optionalString(data, 'address'),
      ownerName: _optionalString(data, 'ownerName'),
      registeredAddress: _optionalString(data, 'registeredAddress'),
      gstin: _optionalString(data, 'gstin'),
      pan: pan is String ? pan : '',
      kycDetails: kycDetails,
      imageUrl: _optionalString(data, 'imageUrl'),
      createdAt: createdAt,
      registrationRevision: data['registrationRevision'] as String?,
      isProfileEdit: data['isProfileEdit'] == true,
      profileEditRevision: data['profileEditRevision'] as String?,
      kycDocuments: [
        for (final kind in BusinessKycKind.values)
          if (kycDocumentKeys.contains(kind.key)) kind,
      ],
    );
  }

  static String _optionalString(Map<String, dynamic> data, String key) {
    final value = data[key];
    return value is String ? value : '';
  }
}
