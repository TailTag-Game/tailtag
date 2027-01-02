# Privacy policy and store answers

This doc supports the player privacy policy
([#562](https://github.com/TailTag-Game/tailtag/issues/562)). The policy text
lives in one place: `services/api/accounts/templates/accounts/privacy.html`.
The API serves it at `/privacy/` on each API host, with no sign-in, no cookies,
and no scripts. This doc holds the store answers, the store URLs, and the rule
that keeps them current. The listing text lives in [store listing](store-listing.md).

## Where the policy is linked

| Place | Link |
| --- | --- |
| The app sign-in screen, before sign-up | "Privacy policy" link |
| The app account menu | "Privacy policy" item |
| The app deletion screen | "Privacy policy" link |
| `/account-deletion/` | A link to `/privacy/` |
| `/privacy/` | A link to `/account-deletion/` and a link to `/terms/` |
| `https://tailtag.app` homepage | "Privacy policy" link |

The app builds the URL from `TAILTAG_API_BASE_URL` plus `/privacy/`. Each build
opens the page on its own API host. If the browser does not open, the app shows
the address as selectable text.

## Store URLs

| Store field | URL |
| --- | --- |
| Play Console: App content › Privacy policy | `https://dev.tailtag.app/privacy/` until `#547` promotes Staging past `150fbe5`, then `https://staging.tailtag.app/privacy/` |
| Play Console: Data safety › Delete account URL | The same host, with `/account-deletion/` |
| App Store Connect: App Privacy › Privacy Policy URL | The same URL as Play |
| App Store Connect: TestFlight › Test Information › Privacy Policy URL | The same URL as Play |

When `#547` promotes Staging past `150fbe5`, the owner updates every field in
this table, Google Auth Platform, and the `https://tailtag.app` homepage from
`dev.tailtag.app` to `staging.tailtag.app`. The public homepage runs at
`https://tailtag.app` (see [public homepage](homepage.md)). Moving the policy
pages themselves to `tailtag.app/privacy` waits for a later decision.

## App Store Connect App Privacy answers

Tracking: No. TailTag shares no data with other companies for advertising and
has no tracking SDK.

| Data type | Collected | Linked to the player | Purpose | Policy row |
| --- | --- | --- | --- | --- |
| Contact Info › Email Address | Yes | Yes | App Functionality | Sign-in |
| Contact Info › Name | Yes | Yes | App Functionality | Sign-in details from Google or Apple, and the display name |
| User Content › Photos or Videos | Yes | Yes | App Functionality | Profile photo and suit photos |
| User Content › Gameplay Content | Yes | Yes | App Functionality | Suits, tags, catches, catch requests, blocks, reports, and player events with their read marks |
| Identifiers › User ID | Yes | Yes | App Functionality | Sign-in account and handle |
| Identifiers › Device ID | Yes | Yes | App Functionality | The installation ID of each phone that a player registers for notifications ([#688](https://github.com/TailTag-Game/tailtag/issues/688)). Enter it with the build of [#692](https://github.com/TailTag-Game/tailtag/issues/692). |
| Other Data › Other Data Types | Yes | Yes | App Functionality | Notification settings (#688). Enter it with the build of #692. |
| Diagnostics › Crash Data | Yes | Yes | App Functionality | App error reports |
| Diagnostics › Performance Data | Yes | Yes | App Functionality | Server error, trace, and performance reports, and the API call durations in app error reports |
| Diagnostics › Other Diagnostic Data | Yes | Yes | App Functionality | Server request logs, and the app events and network type in app error reports |
| Location › Coarse Location | Yes | Yes | App Functionality | Sign-in sessions: Clerk records the city and country of each session |
| Precise Location, Usage Data, Health, Financial, Contacts, Browsing History, Search History, Sensitive Info, Purchases | No | | | |

A player event records something that happened to a player, such as an approved
catch. Its read mark is a yes or no with no time, and only the unread sign in the
app uses it. The event also records whether and when TailTag tried to send a
notification for it ([#689](https://github.com/TailTag-Game/tailtag/issues/689) W16). TailTag treats it as game state, so Usage Data stays No. Neither
store names this case. The owner decided it on 01-01-2027
([#687](https://github.com/TailTag-Game/tailtag/issues/687) E6).

An installation ID identifies one copy of the app on one phone, and TailTag links
it to an account. Google names it in its definition of device IDs. Neither store
names notification settings. The owner decided on 01-01-2027 that they are not
gameplay, so they use the general type of each store (#688 P16).

No released app sends an installation ID or a notification setting before the
build of #692. The owner enters the two new Apple rows and the two changed Google
rows, "Other actions" and "Device or other IDs", with that build (#688 P15). Until
then, the store pages show the earlier answers. #692 also adds Google as the
processor of push data.

App error reports hold no player or device identifier. The three Diagnostics
rows still say "linked", because TailTag can connect a report to a player in
two ways. A player can quote the report code to a maintainer. A maintainer can
also join a report to a server log line by its `Rndr-Id`, and Render request
logs hold IP addresses. Apple counts data as linked when the developer can
connect it back to a person. See
[ADR 0014](../adrs/0014-use-sentry-for-v0-mobile-diagnostics.md).

Server request logs hold IP addresses. TailTag does not use them to find a
location. Clerk records the approximate location of each sign-in session, so
Coarse Location is Yes. The owner makes sure in the Clerk dashboard that the
session list shows a city and country. If it does not, Coarse Location changes
to No in the policy and here.

iPhone tag scanning uses Apple's on-device Vision framework, so the App Privacy
answers have no ML Kit rows.

## Google Play Data safety answers

| Question | Answer |
| --- | --- |
| Does the app collect or share any required user data types? | Yes |
| Is all collected data encrypted in transit? | Yes, HTTPS only |
| Do you provide a way for users to request that their data is deleted? | Yes, in the app and at `/account-deletion/` |
| Is data shared with third parties? | No. Clerk, Render, Cloudflare, Sentry, and Google ML Kit process data for TailTag as service providers. ML Kit does not transfer its data to third parties. |

| Data type | Collected | Required or optional | Purposes | Policy row |
| --- | --- | --- | --- | --- |
| Personal info › Email address | Yes | Required | App functionality, Account management | Sign-in |
| Personal info › Name | Yes | Required | App functionality, Account management | Display name, and sign-in details from Google or Apple |
| Personal info › User IDs | Yes | Required | App functionality, Account management | Sign-in account and handle |
| Photos and videos › Photos | Yes | Optional | App functionality | Profile photo and suit photos |
| App activity › Other user-generated content | Yes | Optional | App functionality | Suit names, bios, and tags |
| App activity › Other actions | Yes | Required | App functionality | Gameplay: catches, catch requests, blocks, convention sign-ups, and player events with their read marks ([#687](https://github.com/TailTag-Game/tailtag/issues/687)). Reports that a player sends, and reports about a player ([#567](https://github.com/TailTag-Game/tailtag/issues/567)). Notification settings (#688), from the build of #692. |
| App info and performance › Crash logs | Yes | Required | App functionality, Analytics | App error reports |
| App info and performance › Diagnostics | Yes | Required | App functionality, Analytics | Server error, trace, and performance reports, server request logs, app error reports, and Google ML Kit diagnostics |
| Location › Approximate location | Yes | Required | Fraud prevention, security, and compliance | Sign-in sessions: Clerk records the city and country of each session |
| Device or other IDs | Yes | Required | Analytics. From the build of #692, also App functionality. | Google ML Kit sends device and per-installation identifiers for diagnostics and usage analytics. TailTag stores the installation ID of each phone that a player registers for notifications (#688). The answer stays Required, because a player cannot turn off ML Kit. |
| Precise location, Financial info, Health, Messages, Audio, Files, Calendar, Contacts, Web browsing | No | | | |

Crash logs list Analytics because Google's definition of Analytics includes
finding and fixing crashes. Suit names, bios, and tags are Optional because a
player chooses whether to add a suit.

## Content rating answers

These are the answers that the owner enters in the Play content rating
questionnaire, the Play target audience section, and the Apple age rating
questionnaire. Before this section, they had no durable home in the
repository. Report and block tools came with
[#567](https://github.com/TailTag-Game/tailtag/issues/567).

| Store | Question | Answer |
| --- | --- | --- |
| Play | App category | Game |
| Play | Users can interact or share content with other users | Yes. Players see suit names, suit bios, suit photos, handles, and display names. |
| Play | Users can report other users or content | Yes. The app has "Report suit" and "Report player". |
| Play | Users can block other users | Yes. A suit owner can block a player from catch requests for the convention. |
| Play | Shares the player's physical location with other users | No |
| Play | Digital purchases | No |
| Play | Target age group | 18 and older |
| Apple | User-generated content | Yes. Suit names, suit bios, suit photos, handles, and display names. |
| Apple | Messaging and chat | No |
| Apple | Ways to report and block | Yes. The same report and block tools as on Play. |

Apple guideline 1.2 asks an app with user content to filter it, let players
report it, let players block abusive users, and publish contact details. The
operator console report queue and the profile and suit enable switches do the
filtering. See [operator console](operator-console.md). The policy page gives
the contact address.

The owner sets the Apple age rating before the first App Store submission. If
a store question changes its wording, the owner updates this table to match.

## Keep the policy current

A change that adds player data, moves it to another service, or keeps it longer
must update these in the same pull request:

- the policy text and its "Last updated" date
- the store answers in this doc
- the policy facts in `docs/operations/account-deletion.md`, when deletion or
  retention changes

After the merge, the owner updates the store answers in App Store Connect and
Play Console. If a table above names a later build, the owner waits for that build. For a large change, the owner tells players before it applies.

## Review

The owner published the V0 policy without a legal review. TailTag runs a
controlled test with adult testers. A legal review comes before a public store
launch.
