enum AccountRole {
  customer('Customer', 'Full name'),
  business('Business', 'Business name');

  const AccountRole(this.label, this.nameLabel);

  final String label;
  final String nameLabel;
}

class AccountProfile {
  const AccountProfile({
    required this.role,
    required this.name,
    this.email = '',
    this.mobile = '',
  });

  factory AccountProfile.fromData(Map<String, dynamic> data) {
    final role = AccountRole.values
        .where((role) => role.name == data['role'])
        .firstOrNull;
    final name = data['name'];
    if (role == null || name is! String) {
      throw const FormatException('Invalid account profile.');
    }
    return AccountProfile(
      role: role,
      name: name,
      email: data['email'] is String ? data['email'] as String : '',
      mobile: data['mobile'] is String ? data['mobile'] as String : '',
    );
  }

  final AccountRole role;
  final String name;
  final String email;
  final String mobile;

  bool get hasPaymentContact => validMobile(mobile) && validEmail(email);

  static String cleanMobile(String value) =>
      value.replaceAll(RegExp(r'[\s-]'), '');

  static bool validMobile(String value) =>
      RegExp(r'^(?:\+91)?[6-9]\d{9}$').hasMatch(cleanMobile(value));

  static bool validEmail(String value) =>
      value.length <= 254 &&
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value);
}
