import "package:flutter_test/flutter_test.dart";
import "package:tailtag_mobile/core/auth/auth_failure.dart";
import "package:tailtag_mobile/core/auth/sign_in_methods.dart";

const _email = EmailMethod(id: "e1", address: "me@example.com");
const _relay = EmailMethod(id: "e2", address: "x@PrivateRelay.appleid.com");
const _google = LinkedAccount(id: "g", provider: LinkedProvider.google);
const _apple = LinkedAccount(id: "a", provider: LinkedProvider.apple);

SignInMethods _methods({
  List<EmailMethod> emails = const [],
  List<LinkedAccount> accounts = const [],
  bool email = true,
  bool google = true,
  bool apple = true,
}) => SignInMethods(
  emails: emails,
  accounts: accounts,
  emailCodeEnabled: email,
  googleEnabled: google,
  appleEnabled: apple,
);

void main() {
  // The removal rule (#571 AC21, AC22). No passkey is an input at all.
  final cases = <({String label, SignInMethods methods, String id, bool can})>[
    (
      label: "the only method",
      methods: _methods(emails: [_email]),
      id: "e1",
      can: false,
    ),
    (
      label: "Google, with an email left",
      methods: _methods(emails: [_email], accounts: [_google]),
      id: "g",
      can: true,
    ),
    (
      label: "Google, with an email left but email codes off",
      methods: _methods(emails: [_email], accounts: [_google], email: false),
      id: "g",
      can: false,
    ),
    (
      label: "an email, with Google left",
      methods: _methods(emails: [_email], accounts: [_google]),
      id: "e1",
      can: true,
    ),
    (
      label: "an email, with Google left but Google off",
      methods: _methods(emails: [_email], accounts: [_google], google: false),
      id: "e1",
      can: false,
    ),
    (
      label: "an email, with Apple left on iOS",
      methods: _methods(emails: [_email], accounts: [_apple]),
      id: "e1",
      can: true,
    ),
    (
      label: "an email, with Apple left on Android",
      methods: _methods(emails: [_email], accounts: [_apple], apple: false),
      id: "e1",
      can: false,
    ),
    (
      label: "Apple, with only its relay address left",
      methods: _methods(emails: [_relay], accounts: [_apple]),
      id: "a",
      can: false,
    ),
    (
      label: "Apple, with a real address left",
      methods: _methods(emails: [_relay, _email], accounts: [_apple]),
      id: "a",
      can: true,
    ),
    (
      label: "an email, with a relay address and Apple left on Android",
      methods: _methods(
        emails: [_relay, _email],
        accounts: [_apple],
        apple: false,
      ),
      id: "e1",
      can: false,
    ),
    (
      label: "Google, with a relay address and Apple left on Android",
      methods: _methods(
        emails: [_relay],
        accounts: [_google, _apple],
        apple: false,
      ),
      id: "g",
      can: false,
    ),
    (
      label: "Google, with a relay address and Apple left on iOS",
      methods: _methods(emails: [_relay], accounts: [_google, _apple]),
      id: "g",
      can: true,
    ),
    (
      label: "an email, with a relay address left after Apple is gone",
      methods: _methods(emails: [_relay, _email]),
      id: "e1",
      can: false,
    ),
  ];
  for (final c in cases) {
    test("removing ${c.label}: ${c.can ? "allowed" : "refused"}", () {
      expect(c.methods.canRemove(c.id), c.can);
    });
  }

  test("Add shows only for an enabled provider that is not linked", () {
    expect(_methods().canAddGoogle, isTrue);
    expect(_methods(google: false).canAddGoogle, isFalse);
    expect(_methods(accounts: [_google]).canAddGoogle, isFalse);
    expect(_methods().canAddApple, isTrue);
    expect(_methods(apple: false).canAddApple, isFalse);
    expect(_methods(accounts: [_apple]).canAddApple, isFalse);
  });

  test("no printed value holds an address or an identifier", () {
    const account = LinkedAccount(
      id: "secret-id",
      provider: LinkedProvider.google,
      address: "me@example.com",
    );
    const result = EmailAdditionResult(
      emailId: "secret-id",
      oldAddressFailure: AuthEmailLinkedFailure(),
    );
    expect(
      "$_email $account $result",
      allOf(isNot(contains("@")), isNot(contains("secret-id"))),
    );
  });
}
