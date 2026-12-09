# V0 dry run evidence, December 2026

Issue: [#546](https://github.com/TailTag-Game/tailtag/issues/546). Spec: [refinement comment](https://github.com/TailTag-Game/tailtag/issues/546#issuecomment-7245273496) and [amendment](https://github.com/TailTag-Game/tailtag/issues/546#issuecomment-7286739249). Tester guide: [v0-dry-run-tester-guide.md](v0-dry-run-tester-guide.md).

Status: draft. The server results are complete. The tester rows and the close-out rows wait for the owner.

This record names testers only by the labels T1 to T4. It holds no name, handle, email address, Clerk identifier, request ID, QR payload, or install link. All times are Eastern Time (ET) unless a row says UTC.

## Round details

| Item | Value |
| --- | --- |
| Environment | Render Development |
| Window | 12-04-2026 through 12-08-2026. The owner moved it from 12-07 through 12-13 in the [status update](https://github.com/TailTag-Game/tailtag/issues/546#issuecomment-7368495288) on 12-03-2026. |
| Development API commit | `3d6414b129671141a52eb9623c129778402e786f`. It was live for the whole window. No deploy ran from 11-30-2026 to 12-08-2026. |
| Store build | TODO(owner): build number, version, and the full `main` commit hash of each store build that testers installed. |
| Convention | "TailTag Dry Run", Active for the window. TODO(owner): its time zone. |
| Passkey flag | `passkeys_enabled` was on. `/api/feature-flags/` returned `true` on 12-03-2026 and on 12-08-2026. |
| Feedback channel | `#v0-dry-run` on the TailTag Discord |
| Tag channel | `#v0-dry-run-tags`. Testers posted their shared tag images there. |
| Freeze | Posted in `#v0-dry-run` before the window. No commit landed on `main` from 12-04-2026 to 12-08-2026. |

## Testers

Each contributor tester used an iPhone. No contributor joined with an Android phone. The owner joined with a test Android phone to make cross-platform catches possible. See AC24 below.

| Label | Role | Platform | Device | OS | Build | Sign-up method | Install |
| --- | --- | --- | --- | --- | --- | --- | --- |
| T1 | Owner | Android | TODO | TODO | TODO | TODO | TODO: reset phone or first install |
| T2 | Contributor | iOS | TODO | TODO | TODO | TODO | TODO: first install or had TailTag |
| T3 | Contributor | iOS | TODO | TODO | TODO | TODO | TODO |
| T4 | Contributor | iOS | TODO | TODO | TODO | TODO | TODO |

If more than four people tested, add rows T5 and up.

## Owner setup

| AC | State | Notes |
| --- | --- | --- |
| AC15 | Done | The live association records list three Play app signing certificates and the upload key certificate for `app.tailtag`. No keystore is in the repository. |
| AC16 | Done | Owner confirmed. See Store build above for the commit. |
| AC17 | Done | Owner confirmed the Clerk and Google Cloud registrations. |
| AC18 | Done | On 12-03-2026, `assetlinks.json` on the Development Frontend API host listed five SHA-256 values for `app.tailtag`. They are three app signing keys, the upload key, and one debug key. The Digital Asset Links `statements:list` call returned the same five. |
| AC19 | Done | The flag was on before the owner smoke and for the whole window. |
| AC20 | Done | Build 2 passed the owner checks on an Android phone and an iPhone, per the status update. |
| AC21 | Done | Owner confirmed one Active convention. |
| AC22 | Not needed | Development builds accepted any Google account. The owner did not add test users. |
| AC23 | Done | The owner invited each iPhone tester to App Store Connect and added them to the TestFlight group. |
| AC24 | Not met | No contributor joined with an Android phone. On 12-04-2026, the owner chose to start with the owner's test Android phone. On 12-08-2026, the owner moved this proof to [#547](https://github.com/TailTag-Game/tailtag/issues/547). |
| AC25 | Done | `#v0-dry-run` is private. |
| AC26 | Done | The owner posted the freeze and the install links in `#v0-dry-run`. |

## Live results

Each result is Pass, Fail with a defect link, Not met with a reason, or TODO.

| AC | Result | Notes |
| --- | --- | --- |
| AC27 | Not met | No contributor installed from the Play internal track. Only T1, the owner, used Android. On 12-08-2026, the owner moved this proof to [#547](https://github.com/TailTag-Game/tailtag/issues/547), so #546 closes without it. |
| AC28 | TODO | Name the tester whose iPhone never had TailTag. |
| AC29 | TODO | Record each sign-up method per platform. The Clerk Development dashboard shows the method of each new user. Copy no identifier. |
| AC30 | TODO | Record one passkey sign-in on each platform. |
| AC31 | TODO | The server shows 3 profile saves, 3 convention joins, 4 new suits, 4 suit activations, and 17 tag reads. No operator write was needed. Confirm which tester did each step. |
| AC32 | TODO | The server shows 7 catches: 6 approved by the suit owner and 1 approved automatically. Record the two testers, their platforms, and the scan method for each direction. |
| AC33 | TODO | Record each Discord report and its confirmation. File each confirmed defect. See Defects and follow-ups. |
| AC34 | Pass | Release builds do not register `/debug/auth` (G19). TODO(owner): confirm that no operator console identifier entered this record. |

## Server results

These counts come from the Render Development logs, read on 12-09-2026. They use the API request log lines and their route templates. They cover the full window, from 12-04-2026 00:00 through 12-08-2026 23:59.

### Activity

| Day | API requests | Writes |
| --- | --- | --- |
| Friday 12-04 | 981 | 24 |
| Saturday 12-05 | 1490 | 46 |
| Sunday 12-06 | 318 | 4 |
| Monday 12-07 | 299 | 2 |
| Tuesday 12-08 | 119 | 2 |

| Action | Requests |
| --- | --- |
| `PUT profile/` | 3, all 200 |
| `POST conventions/enrollments/` | 3, all 201 |
| `POST fursuits/` | 4, all 201 |
| `PUT fursuits/{id}/photo/` | 2, all 200 |
| `PATCH fursuits/{id}/` | 7, all 200 |
| `POST fursuits/{id}/tag/replace/` | 1, 200 |
| `PUT profile/avatar/` and `DELETE profile/avatar/` | 6 uploads and 1 removal |
| `PUT conventions/{id}/fursuit-activations/{id}/` | 4, all 200 |
| `PUT conventions/{id}/fursuit-activations/{id}/catch-session/` | 19, all 200 |
| `POST catches/preview/` | 12: 10 found a suit, 1 refused a self-catch, and 1 found a suit that was not out for catching |
| `POST catches/requests/` | 7 created and 1 repeat of an existing catch |
| `POST catches/incoming-requests/{id}/approve/` | 6, all 200. No decline and no request left pending. |
| `DELETE account/` | 2, both 204, at about 00:07 and 02:07 on 12-08 |

The domain outcomes agree. Catch sessions started 14 times. Owners ended 5, and 5 expired after 12 hours. The nightly `tailtag-cleanup-dev` job ran each night and deleted nothing.

### Reliability

- The API returned no 5xx response in the window.
- The median request took 9 ms. The 95th percentile was 95 ms, and the 99th was 230 ms.
- Only uploads and deletions took more than 1 second. The slowest was a 2.8-second suit photo upload. The app allows 60 seconds for an upload.
- The Development database restarted at 10:40:11 on 12-08 and served again at 10:41:28. The readiness check failed 20 times in those 77 seconds. No player request arrived during the restart. TODO(owner): make sure that the Render events show a planned maintenance.

### Rejected requests

All 21 rejected reads were 401 responses in three bursts. Each burst rejected every read that the app sent at that moment, in under 1 ms each. This matches [#540](https://github.com/TailTag-Game/tailtag/issues/540): the app sends requests with no token after a Clerk token fetch fails.

| Time | Requests |
| --- | --- |
| 12-04 17:48:48 | 11 |
| 12-05 08:50:47 | 2 |
| 12-06 23:00:27 | 8 |

## Defects and follow-ups

| Source | Finding | Issue |
| --- | --- | --- |
| Server logs and a tester report on 12-04 | The 401 bursts above. A tester saw "TailTag could not confirm your account" and reported it at 19:33 on 12-04. The only 401s near that time are the 17:48 burst. | [#540](https://github.com/TailTag-Game/tailtag/issues/540), known before the round |
| Tester report on 12-04 | A tester saw "The server is taking too long to answer" at about 22:28. No request reached Render from 22:10 to 22:28:43. Then about 20 requests arrived together and passed. The cause was on the phone or its network. | [#581](https://github.com/TailTag-Game/tailtag/issues/581) adds the app diagnostics that can show the cause |
| Round setup | The tester guide and the data rule amendment showed the old window. This pull request corrects them. | None |
| Server logs | Two accounts were deleted at about 00:07 and 02:07 on 12-08, on the last day of the window. The amendment asks testers to wait until the window ends. | None |
| Discord | TODO(owner): add each confirmed report. | TODO |

## Close-out

| AC | State | Notes |
| --- | --- | --- |
| AC35 | TODO | Delete each remaining contributor account and extra dry-run account by 12-15-2026. The owner's standing Development account stays. |
| AC36 | TODO | Turn off `passkeys_enabled`, pause "TailTag Dry Run", and set each convention that the round paused back to Active. Record any convention that the readiness guard refuses. |
| AC37 | TODO | This record meets AC37 when every TODO above is filled and AC35 and AC36 are done. This pull request also returns the Development data rule to synthetic data only. |
