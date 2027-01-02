# Send push notifications through Firebase from a background worker

**Status:** accepted (01-01-2027)

**Related issues:** [#575](https://github.com/TailTag-Game/tailtag/issues/575) (this decision and its approved criteria), [#646](https://github.com/TailTag-Game/tailtag/issues/646) (the inbox, which reads the same events), [#662](https://github.com/TailTag-Game/tailtag/issues/662) (the locks in catch submission)

The owner approved this ADR by merging it on 01-01-2027. The build work for #575 started after that merge.

This ADR adds the first background worker to the hosting decision in [ADR 0011](0011-move-v0-hosting-from-railway-to-render.md). That decision and [ADR 0013](0013-run-catch-request-cleanup-as-render-cron-jobs.md) stay in force.

Terms used here:

- Firebase Cloud Messaging (FCM) is the push service of Google. It sends to Android phones itself, and it sends to iPhones through the push service of Apple.
- A suiter is the owner of a suit.
- An event is a stored record of something that happened to one player.
- An alert is a notification on a phone.
- The worker is a background process that reads events and sends alerts. It accepts no network traffic.
- The sending access is any credential that can send an alert through FCM.
- An installation ID is the Firebase identifier of one copy of the app on one phone.

## Context and constraints

The app sends no notifications. A suiter does not know about a catch request until they open the app, so requests wait and some expire. A catcher does not know when the suiter approves a request.

A push service needs a provider, a place that sends, and a credential. Each choice is hard to change after players have the app. The provider also becomes a new processor of player data.

Facts that shape the decision:

- The backend has one web service, one daily cron job, and one database for each environment. It has no worker.
- The API reached its CPU limit in the rush tests of [#662](../specs/2026-12-29-shared-catch-locks-proof.md), so a catch submission must do little extra work.
- The repository is public. The owner builds the store apps on a local machine, so GitHub never sees those files.
- The Render workspace uses the Pro plan (ADR 0011). On that plan, Render can give one service [short-lived Google credentials](https://render.com/docs/oidc).
- FCM replaced the push token with the installation ID. Google [says](https://firebase.google.com/docs/cloud-messaging/send-message) that it will remove the token field.

Constraints:

- The server decides whether a catch is valid, who gets an alert, and which text it has.
- No stored event can contain a name or free text, because an alert can show on a lock screen.
- Request history has a deletion deadline, and an event must not outlive it.
- A failure of the provider must not slow or stop a catch.

## Decision

Use FCM for iPhone and Android. Send every alert from one background worker on Render.

### Permanent rules

The owner set these rules on 12-27-2026. They apply to this design and to every later change of it. Only the owner can change them, with a new ADR.

| # | Rule | How the design keeps it |
| --- | --- | --- |
| 1 | No endpoint accepts notification text, a recipient, or a push token to send to. | A signed-in player can register and remove only their own phone. The texts are fixed in the server code. |
| 2 | Only the worker holds the sending access. The app and the public API never hold it. | Google trusts the service ID of the worker and no other service. |
| 3 | Automated tests fail if a repeated or rejected catch creates an event. | The tests cover repeats, refusals, failed transactions, and a new request after a withdrawal. |
| 4 | Secret scanning runs on every change and on the finished app builds. | GitHub scanning stays on, each pull request has a scan, and each store build passes a scan before its upload. |
| 5 | The team rehearses the revocation of the sending access and of the Apple push key before launch. | The operator switch stays off until the rehearsal has a written record. |
| 6 | A suiter gets at most one alert for each player, suit, and convention. Each decline of that player allows one more. A withdrawal and a new request never allow one. | A database constraint allows one suiter event for each player, suit, convention, and number of counted declines. Undo and restore remove a decline from the count. |

### How an alert goes out

1. The API saves the catch change and its event in one transaction. It never contacts Firebase.
2. The worker reads new events from PostgreSQL. It reads the current number again before it sends, for example the number of pending requests.
3. The worker sends a fixed text, a kind, and a number to FCM.
4. FCM sends the alert to the phone. The app opens a known TailTag screen and accepts no link from the alert.

The inbox in #646 reads the same events and needs no provider.

### Parts

| Topic | Decision |
| --- | --- |
| Worker | A Render background worker on the `0.5c-512mb` plan. Development gets the first one. Staging gets one when [#547](https://github.com/TailTag-Game/tailtag/issues/547) or [#616](https://github.com/TailTag-Game/tailtag/issues/616) needs it. |
| Sending access | Short-lived Google credentials from Render managed OpenID Connect (OIDC), a standard way for one service to prove its identity to another. TailTag stores no Google key. |
| Google role | The worker acts as one Google service account, so the owner can disable it in one step. Its custom role holds only the permission to send messages. |
| Apple push key | Firebase holds it, because Firebase sends to Apple. It works only for `app.tailtag`, if Firebase accepts such a key. No TailTag service holds it. |
| Phone identifier | The installation ID, which belongs to one signed-in account at a time. |
| Firebase projects | One project for each environment, with Google Analytics off. |
| App configuration | Optional, and outside the repository. A build without it has no notifications. The app does not contact Firebase before the player turns on notifications. |
| Tests and simulations | A fake sender. No test or simulation contacts Firebase. |
| Operator switch | It turns all alerts off. It starts in the off state. |

The settings, the texts, the limits, and the full criteria are in #575.

## Alternatives considered

Provider:

| Option | Why not |
| --- | --- |
| The Apple service and FCM, each used directly | Google then handles no iPhone alerts. It needs two integrations, two credentials on the worker, and two sets of failures to handle. The owner chose one integration. |
| Another push company | It sends through the same Apple and Google services, so it adds one more processor of player data. |
| No push, only the inbox | A suiter in suit does not open the app, so requests still wait. |

Place that sends:

| Option | Why not |
| --- | --- |
| The web service | It breaks rule 2. A slow provider can also hold an API process during a rush. |
| A Render cron job each minute | An alert can arrive a minute or more after the catch. A suiter then does not connect the buzz with the player in front of them. |
| A task queue product | PostgreSQL already holds the events, and the volume is small. A queue adds a service and a second store. |

Sending access:

| Option | Why not |
| --- | --- |
| A stored Google service account key on the worker | It works until someone revokes it, so a leak gives lasting access. It stays out unless the owner decides again. |

## Consequences and risks

- Google handles the iPhone alerts too. It gets the alert text, the installation ID, and the Apple push token of the phone. The owner accepted this.
- Firebase keeps an installation ID until a delete call, and then [needs up to 180 days](https://firebase.google.com/support/privacy) to remove it. The privacy policy must say so. TailTag deletes its own copy at once.
- [ADR 0014](0014-use-sentry-for-v0-mobile-diagnostics.md) rejected Firebase Crashlytics because it sends an installation identifier. That rule covers error reports, and it stays. A push service cannot work without an identifier of the phone, so the app creates one only for players who turn on notifications.
- The worker costs [$7 each month](https://render.com/pricing) for each environment. FCM has [no charge](https://firebase.google.com/pricing). Both prices are from 01-01-2027.
- FCM [limits one phone](https://firebase.google.com/docs/cloud-messaging/throttling-and-quotas) to 20 alerts in a burst, and then one every 3 minutes. The design in #575 groups alerts for this reason. A very long rush can still delay them.
- A person with access to the Firebase console can send any text to players. Rule 1 does not stop that. The access list stays short, and each account on it uses two-step sign-in.
- The app contains a Firebase configuration key. Google says that this key [is not a secret](https://firebase.google.com/docs/projects/api-keys), but scanners report it. The build scan needs one exception for that exact key.
- The worker never sends an alert twice, so a crash can lose one. The request stays in the review list.
- The worker is one more service to deploy and watch. On Staging it needs its own step in the promotion checklist.
- A player with a real account and a real tag code can still cause an alert. Rule 6, blocks, and tag replacement limit this, but they do not remove it.

## Validation and rollback

The official documents do not settle these points. The work on #575 must prove them before launch:

| Point | If it fails |
| --- | --- |
| Firebase accepts the Render credentials of the worker. | The work stops, and the owner decides. A stored key needs an amendment of this ADR. |
| The API service cannot get the sending access. | The launch waits until rule 2 holds. |
| An alert arrives on a real iPhone and a real Android phone with the app closed, and a later alert buzzes again. | The owner decides on a change to the design in #575. |
| The rehearsal of rule 5 works, and catches continue during it. | The launch waits. |

Rollback has three levels:

1. The operator switch stops all alerts within 1 minute. The app, the events, and the inbox continue to work.
2. If the sending access leaks, the owner disables the Google service account. Google [stops its access at once](https://docs.cloud.google.com/iam/docs/keys-disable-enable). If the Apple key leaks, the owner revokes it at Apple.
3. To remove push, the owner deletes the worker and the Firebase projects. A later app build removes the Firebase code.

A different provider needs a new ADR, a new app build, and a new registration of each phone. The events and the inbox do not depend on the provider, so they stay.
