import 'dart:typed_data';

bool isValidKycMobile(String value) =>
    RegExp(r'^(?:\+?91)?[6-9][0-9]{9}$')
        .hasMatch(value.replaceAll(RegExp(r'[\s()-]'), ''));

enum BusinessKycKind {
  pan('pan', 'PAN'),
  gst('gst', 'GST registration certificate'),
  registration('registration', 'Business registration proof'),
  authorization('authorization', 'Authorization letter'),
  addressProof('addressProof', 'Business address proof'),
  ownerIdentity('ownerIdentity', 'Owner identity proof');

  const BusinessKycKind(this.key, this.label);

  final String key;
  final String label;

  String get registrationLabel => switch (this) {
    pan => 'PAN card',
    registration => 'Business registration certificate / business license',
    ownerIdentity => 'Owner / authorized representative ID proof',
    _ => label,
  };

  String get registrationHint => switch (this) {
    pan => 'Optional',
    registration => 'As applicable',
    gst || authorization => 'If applicable',
    ownerIdentity || addressProof => 'If required',
  };

  static const registrationKinds = [
    pan,
    registration,
    gst,
    ownerIdentity,
    addressProof,
  ];
}

class BusinessKycDocument {
  BusinessKycDocument({required this.name, required Uint8List bytes})
    : bytes = bytes.asUnmodifiableView() {
    if (bytes.length > maxBytes) {
      throw const FormatException('Each document must be 4 MB or smaller.');
    }
    final lowerName = name.toLowerCase();
    final isPdf =
        lowerName.endsWith('.pdf') &&
        bytes.length >= 5 &&
        bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46 &&
        bytes[4] == 0x2d;
    final isPng =
        lowerName.endsWith('.png') &&
        bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0d &&
        bytes[5] == 0x0a &&
        bytes[6] == 0x1a &&
        bytes[7] == 0x0a;
    final isJpeg =
        (lowerName.endsWith('.jpg') || lowerName.endsWith('.jpeg')) &&
        bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff;
    if (!isPdf && !isPng && !isJpeg) {
      throw const FormatException(
        'Choose a valid PDF, JPG, JPEG, or PNG file.',
      );
    }
  }

  static const maxBytes = 4 * 1024 * 1024;
  final String name;
  final Uint8List bytes;
}

/// Metadata for a document already stored for a business. File bytes and the
/// storage path are intentionally never exposed to the Flutter client.
class BusinessKycDocumentInfo {
  const BusinessKycDocumentInfo({
    required this.contentType,
    required this.sizeBytes,
  });

  final String contentType;
  final int sizeBytes;

  String get formatLabel => switch (contentType) {
    'application/pdf' => 'PDF',
    'image/jpeg' => 'JPG',
    'image/png' => 'PNG',
    _ => 'File',
  };

  String get sizeLabel {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
