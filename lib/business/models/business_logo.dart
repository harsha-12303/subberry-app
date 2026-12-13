import 'dart:typed_data';

/// An image selected by a business owner for use as their public logo.
class BusinessLogo {
  const BusinessLogo({required this.name, required this.bytes});

  /// The client and server both enforce this limit before the image is stored.
  static const maxBytes = 2 * 1024 * 1024;

  final String name;
  final Uint8List bytes;
}
