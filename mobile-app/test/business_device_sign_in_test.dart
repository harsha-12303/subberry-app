import 'package:customer_business_portal/business_device_sign_in.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a returning mobile number uses its saved credential on this device',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final requests = <(String, String, bool)>[];
      final device = BusinessDeviceSignIn(
        projectId: 'business-test',
        authenticate: (email, password, {required register}) async {
          requests.add((email, password, register));
        },
      );

      await device.signIn('9876543210');
      await device.signIn('9876543210');
      await device.signIn('9123456789');

      expect(isBusinessDeviceEmail(requests[0].$1), isTrue);
      expect(requests[0].$3, isTrue);
      expect(requests[1], (requests[0].$1, requests[0].$2, false));
      expect(requests[2].$1, isNot(requests[0].$1));
      expect(requests[2].$2, isNot(requests[0].$2));

      FlutterSecureStorage.setMockInitialValues({});
      await device.signIn('9876543210');
      expect(requests[3].$1, isNot(requests[0].$1));
      expect(requests[3].$2, isNot(requests[0].$2));
    },
  );

  test(
    'a retry after an uncertain signup keeps the original credential',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final requests = <(String, String, bool)>[];
      final device = BusinessDeviceSignIn(
        projectId: 'business-test',
        authenticate: (email, password, {required register}) async {
          requests.add((email, password, register));
          if (requests.length == 1) {
            throw FirebaseAuthException(code: 'network-request-failed');
          }
          if (register) {
            throw FirebaseAuthException(code: 'email-already-in-use');
          }
        },
      );

      await expectLater(
        device.signIn('9876543210'),
        throwsA(isA<FirebaseAuthException>()),
      );
      await device.signIn('9876543210');
      await device.signIn('9876543210');

      expect(requests, [
        requests.first,
        requests.first,
        (requests.first.$1, requests.first.$2, false),
        (requests.first.$1, requests.first.$2, false),
      ]);
    },
  );
}
