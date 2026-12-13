String? validateBusinessRegistrationField(String field, String? input) {
  final value = input?.trim() ?? '';
  if (value.isEmpty) {
    return field == 'businessName' ? 'Enter your business name.' : null;
  }
  final limit = switch (field) {
    'businessEmail' => 254,
    'ownerEmail' => 254,
    'registeredAddress' || 'operatingAddress' => 500,
    'state' || 'city' || 'postalCode' => 120,
    'ownerMobile' || 'businessPhone' => 20,
    _ => 120,
  };
  if (value.length > limit) return 'Use $limit characters or fewer.';
  return switch (field) {
    'businessEmail' when !_email.hasMatch(value) =>
      'Enter a valid email address.',
    'ownerEmail' when !_email.hasMatch(value) => 'Enter a valid email address.',
    'businessPhone' when !_phone.hasMatch(value) =>
      'Enter a valid phone number.',
    'ownerMobile' when !_phone.hasMatch(value) => 'Enter a valid phone number.',
    _ => null,
  };
}

final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
final _phone = RegExp(r'^[+0-9() -]{7,20}$');
