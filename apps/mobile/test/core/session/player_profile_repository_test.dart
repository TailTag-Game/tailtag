import "dart:convert";

import "package:flutter_test/flutter_test.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/session/player_profile.dart";
import "package:tailtag_mobile/core/session/player_profile_repository.dart";

import "../../support/api_test_support.dart";

PlayerProfileRepository _repository(FakeHttpClient client) =>
    PlayerProfileRepository(createTestTransport(client));

Future<PlayerProfile> _fetch(String body) =>
    _repository(FakeHttpClient.respond(200, body: body)).fetch();

void main() {
  group("fetch maps the server response", () {
    const incomplete =
        '{"handle": null, "display_name": null, "avatar_url": null, '
        '"onboarding_complete": false, "is_enabled": true, '
        '"handle_change_available_at": null, '
        '"terms_acceptance_required": true}';
    const disabled =
        '{"handle": "finn_42", "display_name": "Finn", '
        '"avatar_url": "https://cdn.example/a.webp", '
        '"onboarding_complete": true, "is_enabled": false, '
        '"handle_change_available_at": "2027-01-17T12:00:00Z", '
        '"terms_acceptance_required": false}';

    test("an incomplete profile keeps its null text fields", () async {
      final profile = await _fetch(incomplete);

      expect(profile.handle, isNull);
      expect(profile.displayName, isNull);
      expect(profile.avatarUrl, isNull);
      expect(profile.onboardingComplete, isFalse);
      expect(profile.isEnabled, isTrue);
      expect(profile.handleChangeAvailableAt, isNull);
      expect(profile.termsAcceptanceRequired, isTrue);
    });

    test("a completed, disabled profile keeps every server value", () async {
      final profile = await _fetch(disabled);

      expect(profile.handle, "finn_42");
      expect(profile.displayName, "Finn");
      expect(profile.avatarUrl, Uri.parse("https://cdn.example/a.webp"));
      expect(profile.onboardingComplete, isTrue);
      expect(profile.isEnabled, isFalse);
      expect(profile.handleChangeAvailableAt, DateTime.utc(2027, 1, 17, 12));
      expect(profile.termsAcceptanceRequired, isFalse);
    });

    const noCompletion =
        '{"handle": null, "display_name": null, "avatar_url": null, '
        '"is_enabled": true, "terms_acceptance_required": true}';
    const noEligibility =
        '{"handle": null, "display_name": null, "avatar_url": null, '
        '"onboarding_complete": false, "terms_acceptance_required": true}';
    const noTerms =
        '{"handle": "finn_42", "display_name": "Finn", "avatar_url": null, '
        '"onboarding_complete": true, "is_enabled": true}';

    for (final body in [noCompletion, noEligibility, noTerms]) {
      test("a 200 with no state flag fails closed: $body", () {
        expect(_fetch(body), throwsA(isA<ApiUnexpectedFailure>()));
      });
    }
  });

  group("save", () {
    const complete =
        '{"handle": "finn_42", "display_name": "Finn", "avatar_url": null, '
        '"onboarding_complete": true, "is_enabled": true, '
        '"terms_acceptance_required": false}';

    test("sends both fields exactly as typed and maps the reply", () async {
      final client = FakeHttpClient.respond(200, body: complete);

      final profile = await _repository(client)
          .save(handle: " Finn_42 ", displayName: "  Finn  ", termsVersion: 1);

      final request = client.requests.single;
      expect(request.method, "PUT");
      expect(request.url, Uri.parse("https://dev.tailtag.app/api/profile/"));
      expect(jsonDecode(utf8.decode(request.bodyBytes)), {
        "handle": " Finn_42 ",
        "display_name": "  Finn  ",
        "terms_version": 1,
      });
      expect(profile.onboardingComplete, isTrue);
    });
  });

  group("acceptTerms", () {
    test("posts the version to /api/profile/terms/ and maps the reply", () async {
      final client = FakeHttpClient.respond(
        200,
        body:
            '{"handle": "finn_42", "display_name": "Finn", "avatar_url": null, '
            '"onboarding_complete": true, "is_enabled": true, '
            '"handle_change_available_at": null, '
            '"terms_acceptance_required": false}',
      );

      final profile = await _repository(client).acceptTerms(termsVersion: 1);

      final request = client.requests.single;
      expect(request.method, "POST");
      expect(
        request.url,
        Uri.parse("https://dev.tailtag.app/api/profile/terms/"),
      );
      expect(jsonDecode(utf8.decode(request.bodyBytes)), {"terms_version": 1});
      expect(profile.termsAcceptanceRequired, isFalse);
    });
  });

  group("patch", () {
    const updated =
        '{"handle": "wolf_42", "display_name": "Wolf", "avatar_url": null, '
        '"onboarding_complete": true, "is_enabled": true, '
        '"handle_change_available_at": "2027-01-17T12:00:00Z", '
        '"terms_acceptance_required": false}';

    test("sends only supplied fields to PATCH /api/profile/", () async {
      final client = FakeHttpClient.respond(200, body: updated);

      final profile = await _repository(client).patch(displayName: "Wolf");

      final request = client.requests.single;
      expect(request.method, "PATCH");
      expect(request.url, Uri.parse("https://dev.tailtag.app/api/profile/"));
      expect(jsonDecode(utf8.decode(request.bodyBytes)), {
        "display_name": "Wolf",
      });
      expect(profile.handle, "wolf_42");
      expect(profile.displayName, "Wolf");
      expect(profile.handleChangeAvailableAt, DateTime.utc(2027, 1, 17, 12));
    });
  });
}
