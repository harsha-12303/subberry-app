# Subberry

Subberry is a Flutter app for Android and iOS phones. The welcome screen opens Customer Login or Business Login.

## Repository layout

| Folder | Contents |
| --- | --- |
| [mobile-app/](mobile-app/) | Flutter source, Android and iOS projects, assets, and app tests |
| [firebase-backend/](firebase-backend/) | Cloud Functions in `functions/`, Firestore rules and indexes, Storage rules, and Firebase emulator configuration |

## Run the app

The Android and iOS apps are configured for the Firebase project `my-first-flutter-app-26c8e`. Connect a phone or start a mobile emulator or simulator, then run these commands from the repository root.

```sh
cd mobile-app
flutter pub get
flutter devices
flutter run -d <device-id>
```

iOS builds require macOS and Xcode. To build an Android debug APK, run `flutter build apk --debug`.

Android release builds require the authorized keystore for this app. Create the git-ignored `mobile-app/android/key.properties` with `storeFile`, `storePassword`, `keyAlias`, and `keyPassword`. Use an absolute keystore path or a path relative to `mobile-app/android`. On Windows, use forward slashes in `storeFile`. For an existing Play listing, use its registered upload key. From `mobile-app`, run `flutter build appbundle --release` for Play or `flutter build apk --release` for a signed APK.

## Accounts and profile storage

Customers can use Google or email and password on Android and iOS. On iOS, they can also use Sign in with Apple. Email customers can register and reset their passwords in the app. New social sign-ins finish setting up their customer profile after authentication.

Cloud Firestore stores customer profiles in `portalProfiles/{uid}`. Each authenticated user can read their own profile and edit its name. The app checks the stored role before opening a customer session.

## Customer experience

Customer sign-in opens Home. Customers can discover businesses, compare plans, open their subscriptions, see the Transactions tabs, and manage their profile. The catalog callable serves pages of published businesses with enabled plans. It supports the existing business and plan documents and excludes private application details. Catalog results stay in memory for the signed-in session. A refresh keeps the last loaded results visible until a fresh page arrives, and overlapping refreshes share one request. Highlights and popularity use stored business data where available. The nearby sort prioritizes the city or area the customer selects.

The Firebase demo emulator supports test membership activation and bill estimates. A Firestore transaction prevents concurrent duplicate activations for the same customer and plan, and stores a copy of the rules in `customerMemberships/{id}`. Expiry is evaluated from the saved date. Customers can read their own subscriptions and mark their own notices as read under `portalProfiles/{uid}/notifications`. Activation, expiry reminders, plan changes, and profile name changes create private notices. Test bill estimates do not change membership balances or write transactions.

### Customer membership checkout

On Android and iOS, **Join for ₹1** opens the same Custom Checkout used by **Pay Bill**. Customers can pay with a UPI app, a credit or debit card, or net banking. Membership purchases are one-time payments collected by Subberry's Razorpay account.

Firebase charges 100 paise for every published membership. The same Razorpay order is reused on retries. The checkout record in `customerMembershipPayments/{checkoutId}` stores the customer, business, plan, payment status and provider references. Firebase verifies capture before recording the successful payment and activating the membership atomically. Test and live memberships use separate activation records.

**Pay Bill** uses the active paid membership discount rules and opens Subberry's Custom Checkout for UPI, credit or debit card, and net banking. Firebase creates the order on Subberry's Razorpay account and verifies capture before recording the receipt, visit, and savings. The customer can reopen an unfinished bill at the same amount to check its payment status. Older app versions need to update before they can pay a bill after the legacy direct UPI function is redeployed. With USE_FIREBASE_EMULATORS=true, non-release builds can simulate a UPI payment for test memberships without moving money or recording success.

For local testing, put the public test `RAZORPAY_KEY_ID` in the ignored `firebase-backend/functions/.env` and the test API secret `RAZORPAY_KEY_SECRET` in the emulator’s ignored `firebase-backend/functions/.secret.local`. Put `RAZORPAY_WEBHOOK_SECRET` in `.secret.local` when testing the webhook. Deploy production from a separate environment that contains the live mode and public key ID. The Firebase CLI loads the base `.env` during deploys, so keep API and webhook secrets out of that file.

For a live deployment, include `RAZORPAY_CHECKOUT_MODE=live` and the public live `RAZORPAY_KEY_ID` in the Functions environment. Store the live API secret as `RAZORPAY_LIVE_KEY_SECRET` and the webhook secret as `RAZORPAY_WEBHOOK_SECRET` in Firebase Secret Manager. Deploy `listCustomerCatalog`, `prepareCustomerMembershipCheckout`, `verifyCustomerMembershipCheckout`, `activateFreeCustomerMembership`, and `razorpayMembershipWebhook` in the existing Functions codebase, and distribute an app build with live checkout support. Older app builds must update before they can create live orders. For sandbox deployments, use `RAZORPAY_CHECKOUT_MODE=test` with the test key pair and `RAZORPAY_KEY_SECRET` in Secret Manager. [Firebase Secret Manager](https://firebase.google.com/docs/functions/config-env#secret-manager)

In the Dashboard mode that matches the deployment, point the webhook at `razorpayMembershipWebhook` and subscribe to `payment.captured`, `payment.authorized`, `payment.failed`, and `refund.processed`. This lets Firebase reconcile payments and refunds when the customer leaves the app. **Check payment status** reconciles directly with Razorpay. Firebase captures matching authorized live payments when needed. [Razorpay webhook setup](https://razorpay.com/docs/webhooks/setup-edit-payments/)

The customer app shares the configured `SUBBERRY_TERMS_URL` and `SUBBERRY_PRIVACY_URL`. Set `SUBBERRY_SUPPORT_URL` when a public support page is available.

## Business login

Select **Continue as Business**, enter a mobile number, and tap **Get OTP**. The app fills the local code `123456`. **Login** opens Business Home using a device-bound Firebase account. Sign in again with the same mobile number on that device to return to the same workspace. Enter the business contact email during registration. Business accounts with a password can use **Email login**. Business Login uses a named Firebase app instance in `my-first-flutter-app-26c8e`, with a separate local authentication session.

## Business applications

Business Home opens on **Overview**. Under **Business overview**, tap **Register your business**. Only the business name is required to submit. The app validates any other details and files you provide. Draft business details, KYC details, and selected files are available under **Continue registration** after sign-in. Submission returns to Overview with **Pending verification** and adds the application to the admin queue. Reviewers can approve, reject, or request corrections. Owners see status changes in real time and receive private in-app notifications with reviewer remarks. An owner can withdraw a pending application, or edit and resubmit an application after withdrawal, rejection, or a request for corrections. Approval unlocks live metrics, Customers, and membership drafts. Tap the business card on Overview to open Business Profile. Owners can tap **Edit details** at the bottom of that page to open the registration editor.

Registration starts in Business Details. Tap a step icon to switch sections, or tap **Done** to open the declarations. KYC accepts PDF, JPG, JPEG, or PNG files up to 4 MB per document. The optional business logo accepts JPG or PNG up to 2 MB. After accepting the declarations, tap **Review Application** to review the application. Set `SUBBERRY_TERMS_URL` and `SUBBERRY_PRIVACY_URL` with `--dart-define` when the official HTTPS links are published.

Business registration, KYC, and review use the callable contract from the [Subberry reference](https://github.com/varshini-blip/sub_berry_app/tree/eb4fe71). The app uses `businessUsers/{uid}` for trusted workspace assignments, `businesses/{businessId}` for the published profile, and owner-scoped callables for drafts and legal details. Business KYC and legacy bank records use private backend paths. The review queue returns private application details only to users with an active `Super Admin` or `Business Verification Admin` custom claim. Both roles can request a five-minute signed link from `viewBusinessKycDocument` for pending applications. Active `Super Admin` users can open submitted KYC images and PDFs for approved businesses and applications in other review states. Assign these claims with the Firebase Admin SDK.

## Bank account verification

Changes submitted through **Edit details** appear in the review queue as **Business edit request**. The approved business profile, bank verification, and listings remain active while the team reviews the proposed changes.

After the business application is approved, the owner can open **Verify bank account** from Overview and submit a UPI ID. The account holder name, bank name, account number, confirmation, and IFSC are optional. The request appears under **Bank account reviews** in the Super Admin portal. The Super Admin opens the request and approves or rejects it. Rejections include a reason that the business owner can see before resubmitting.

After bank verification, the owner can tap the **Bank account** card on Overview to see the approved details. Select **Edit bank details** on that screen to submit changes for Super Admin review. The form shows the existing account number's last four digits. Enter a new number to replace it. Before submitting bank or business details changes, confirm which fields changed and review what happens after submission. Updated payment details take effect after approval.

Previously approved applications are eligible for bank verification. Approved businesses can save membership drafts. Publishing requires a verified bank account for the current business application. Customer membership discovery, subscription history, and emulator test activations are available.

Active Super Admins can read Subberry's Firestore records. On approval, Firebase stores the bank name, account holder, last four digits, IFSC, and `upiId` in `businesses/{businessId}/verification/bankAccountSummary`, which only active Super Admin clients can read. Call `loadBusinessBankReview` with `businessId` to read the current approved `accountSummary`. Pending reviews still use `businessId` and their queue `reference`. Firebase removes the pending bank details after the decision. An owner whose older approval lacks a summary can submit the details for review while the existing approval remains valid.

The web admin portal should use Cloud Functions in `asia-south1`. Load customer profiles from `portalProfiles` with `role == 'customer'`, and businesses from `businesses`. The customer profile document ID is the Firebase Auth UID. For activity records, join `customerId` to that UID and `businessId` to the business document ID. Join captured membership purchase records in `transactions` to the plan by both `businessId` and `planId`. These receipts have `source == 'subberry_membership_checkout'` and carry refund status. An active Super Admin can also read `customerMembershipPayments` for checkout reconciliation and `customerCatalog` and `customerCatalogMetadata` for catalog audits. Use the individual business's `plans` subcollection with an active Super Admin session. To backfill verified live checkout receipts, run `node firebase-backend/functions/scripts/backfill-customer-data.js --project my-first-flutter-app-26c8e --membership-purchases` with authorized application credentials, then add `--apply` to write missing receipts.

Overview and Customers use verified Subberry records from `subscriptions`, `transactions`, and the business-scoped customer and loyalty collections. In **Plans**, each business can create one membership. A draft fills that slot, and the **Create membership** button stays visible and disabled once a membership exists. The annual fee is fixed at ₹1. Businesses can edit the discount progression in their existing membership. The standard loyalty tier configuration lives at `membershipLevels/standard`.

Customer business pages show the business information above its membership. If a business already has multiple legacy plans, the first eligible plan in Firestore document ID order is available for new purchases. Existing subscriptions keep their saved terms.

For Apple sign-in, enable the Sign in with Apple capability for the app identifier in your Apple Developer account and build with its provisioning profile in Xcode. For Android Google sign-in, Firebase already has the debug signing fingerprint. Register the SHA-1 fingerprint for any additional release signing key before distributing a build signed with it.

## Test with local Firebase

From the repository root, install the Functions dependencies and start the Firebase emulators.

```sh
cd firebase-backend
npm --prefix functions ci
firebase emulators:start --config firebase.emulators.json --project demo-account-portal --only auth,firestore,functions,storage
```

In a separate terminal, run `flutter run --dart-define=USE_FIREBASE_EMULATORS=true` from `mobile-app/` on an Android emulator or iOS simulator. This configuration uses an emulator account for the same device-bound Business Login flow.

Run `flutter analyze` and `flutter test` from `mobile-app/`. Run `npm --prefix functions test` from `firebase-backend/`. With the emulators running, run `node functions/scripts/check-onboarding-emulators.js` from `firebase-backend/` to exercise business registration and plan permissions, customer catalog visibility, subscription ownership, duplicate activation, private notifications, and bill estimates.

## Firebase configuration and diagnostics

`FirebaseBootstrap` initializes the default customer Firebase app and the named `business` app. The sessions use their own Firebase Auth and Firestore clients. `USE_FIREBASE_EMULATORS` selects the local demo project. Set `FIREBASE_EMULATOR_HOST`, `FIREBASE_EMULATOR_PROJECT_ID`, or `FIREBASE_FUNCTIONS_REGION` with `--dart-define` when the environment differs from the local defaults.

The mobile app and its Cloud Functions use the named Firestore database `subberry-mumbai` in `asia-south1`. The emulator still uses `(default)`. Firebase Auth uses the existing project and user accounts. The project's US `(default)` database remains available to clients outside the mobile cutover.

Set `SUBBERRY_FIRESTORE_DATABASE=subberry-mumbai` in the production Functions deployment environment. Flutter accepts the same name as a `--dart-define` to override its database selection. The Mumbai Firestore-triggered Functions use the `Mumbai` suffix so they can be deployed independently of the older US triggers. Scope function deploys to the intended endpoints while retaining the older triggers. Any admin portal that needs the same customer, business, or payment data must explicitly select `subberry-mumbai` for its Firestore client.

During the cutover, the gated Mumbai HTTP functions returned maintenance errors until `deploymentState/mumbaiCutover` in Mumbai was set to `ready: true` after data and rules verification. Normal future deployments can omit `SUBBERRY_MUMBAI_CUTOVER_GATE`. Keep the original database available for recovery and reconcile any writes made in Mumbai before reverting traffic.

The catalog, bill quote, and bill checkout preparation functions each configure one warm instance. Search Cloud Logging for `jsonPayload.operation="prepareBill"` and group by `jsonPayload.step` to compare Firestore reads and transactions with Razorpay order requests. Compare warm and cold request latency before and after migration.

`CustomerRepository` owns profile reads and writes. The business repository owns plan and workspace data. The Flutter and Functions `FirestorePaths` definitions centralize existing collection and document names. Profile creation still uses a transaction and a server timestamp. Profile reads use the server so account checks use current data. Rules and indexes are deployed separately from application code.

Flutter's `subberry.diagnostics` log uses structured events with a feature, layer, operation, status, trace ID, and error code on failure. Registration callables pass the same trace ID to Cloud Functions. Search Cloud Logging for `jsonPayload.traceId` to correlate a client request with its server outcome. Diagnostics include error codes and omit request data and exception messages.

Crashlytics collection starts disabled. Set `--dart-define=ENABLE_CRASHLYTICS=true` in a non-emulator Android or iOS release build to enable report uploads. Before enabling a release, verify report delivery in Firebase with a test crash on a test device. On macOS, configure the iOS Crashlytics symbol upload in Xcode so native crash reports can be symbolicated. See the [Flutter Crashlytics setup guide](https://firebase.google.com/docs/crashlytics/flutter/get-started) and [symbol upload guide](https://firebase.google.com/docs/crashlytics/flutter/get-deobfuscated-reports).

## Live Firebase setup

Use the existing project `my-first-flutter-app-26c8e`. The Functions require a billing-enabled Firebase project and a default Cloud Storage bucket. Firebase Phone sign-in is disabled. Business owners sign in using the local code and a separate credential stored in Android Keystore or the iOS Keychain. Resetting app data or switching devices can require account recovery.

Before deploying rules, merge the business workspace rules into the project's current Firestore and Storage rules. The shared project also serves existing apps, and Firebase publishes an entire ruleset at a time. The business review queue index is in `firebase-backend/firestore.indexes.json`. From `firebase-backend/`, deploy the intended Functions with `firebase deploy --config firebase.emulators.json --project my-first-flutter-app-26c8e --only functions:subberry-business:<functionName>`.

Deploy `syncCustomerCatalogBusiness`, `syncCustomerCatalogPlan`, `syncCustomerCatalogBank`, and `listCustomerCatalog` before backfilling the customer catalog. With Application Default Credentials that can read and write the project's Firestore data, run `node firebase-backend/functions/scripts/backfill-customer-data.js --project my-first-flutter-app-26c8e` to see the scope. Add `--apply` to populate the catalog, copy previously recorded live bill payments to the transaction history, and calculate their membership totals. The callable uses the existing catalog query until the backfill marks the new catalog ready. This command uses saved Firestore payment states and makes no Razorpay requests.

Loyalty Streak credits the first bill paid through Subberry in each calendar month, starting at midnight India time. The minimum bill amount applies to discounts. To preview the streak backfill, set `SUBBERRY_FIRESTORE_DATABASE=subberry-mumbai` and run `node firebase-backend/functions/scripts/backfill-customer-data.js --project my-first-flutter-app-26c8e --loyalty-streaks`. Add `--apply` after deploying to recalculate the streaks from verified bill history.
