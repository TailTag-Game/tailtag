# V0 dry-run tester guide

This guide is for the testers in the V0 dry run
([#546](https://github.com/TailTag-Game/tailtag/issues/546)). The dry run is a
short test of TailTag on Render Development. The owner and the contributors
that the owner invites play one test convention together.

The dry run ran from 12-04-2026 through 12-08-2026. The results are in the
[dry-run evidence](v0-dry-run-evidence-2026-12.md). This guide stays as a
record of the round.

## Before you start

Read the data notice first:

- TailTag Development is a test environment. During the dry run, it can hold
  your real email address and your Google or Apple account.
- It also holds your display name, handle, profile photo, suit names, suit
  photos, and catches. The profile photo is optional. If you do not want a real
  photo there, use another picture.
- Do not delete your account during the dry run. Deletion also removes the
  catches that other testers made of your suits.
- After the dry run ends, delete each account you made, as
  [Delete your account](#delete-your-account) says. Within 7 days after the
  dry run ends, the owner deletes any tester account that still exists.
  Deletion removes your sign-in account and all your TailTag data. Render
  backups keep a copy for up to 7 more days.
- See the dry-run amendment in
  [Backend delivery operations](backend-delivery-operations.md#dry-run-amendment-546).

You need:

- An Android phone or an iPhone that never had TailTag on it.
- For Android: Android 8 or later. A passkey needs Android 9 or later.
- For iPhone: an Apple Account that the owner added to the App Store Connect
  team. Accept the email invitation first.
- For Google sign-in: any Google account works. You do not need to tell the
  owner which account you will use.

## Install TailTag

The owner posts the install links in the tester channel `#v0-dry-run` on the
TailTag Discord. The links are not in this repository.

- Android: open the Play internal testing link on your phone. Accept the
  invitation, then install TailTag from the Play Store. Use the Google account
  that the owner added to the tester list.
- iPhone: install TestFlight from the App Store. Open the TestFlight
  invitation, then install TailTag.

## Create your account

The owner gives each tester one sign-up method, so that each method gets a new
account on each platform:

| Platform | Methods to cover |
| --- | --- |
| Android | Email, Google |
| iPhone | Email, Google, Apple |

1. Open TailTag. Use only the method that the owner gave you.
   - Email: enter your email address, then the code from the email.
   - Google: tap "Continue with Google".
   - Apple (iPhone only): tap "Continue with Apple".
2. Complete the profile form with a display name and a handle. A profile photo
   is optional.
3. Keep this account for the rest of the dry run.

If the owner asks you to make a second account with another method, use a
different email address. Clerk links accounts that share an email address, so
a second account with the same address is not new.

## Add a passkey

If the owner asks you to test passkeys:

1. Open the account menu, choose "Sign-in methods", and then "Manage passkeys".
2. Tap "Add a passkey" and follow the system sheet.
3. Sign out, tap "Sign in", then tap "Sign in with a passkey".
4. Make sure that the app shows the same display name and handle.

Passkeys do not work on Android emulators.

## Join the convention and add a suit

1. On the home, tap "Choose a convention". Pick "TailTag Dry Run" and tap
   "Join and enter".
2. Open "Suits" and tap "Add a suit". Add a photo and enter a name.
3. Open the suit. Turn on "Participating", then turn on "Out for catching". The row says "Out until" a time. A catch session lasts
   12 hours. When it ends, turn on "Out for catching" again.
4. Leave "Approve catches automatically" off, so that you approve each catch
   yourself.
5. Tap "Show TailTag". The app shows your suit's TailTag.

You need no help from the owner for these steps. If you get stuck, report it.

## Catch a suit

You and a tester on the other platform catch each other's suit once.

1. Ask the other tester to show their tag. In person, they hold up the tag
   screen. Remotely, they tap "Share tag image" and send the picture, and you
   open it on another screen, such as a laptop.
2. Tap "Scan QR code" and point the camera at the tag. The preview shows the
   suit photo, the suit name, and the convention.
3. Slide the "Catch {name}" button up to the top and let go. The app says
   "Catch sent". The request shows under "Requests".
   - If your text is large, the button has no arrow. Tap it to send the catch.
   - If you cannot slide, tap the button. A plain button shows in its place.
     Wait one second, and then tap the plain button to send the catch.
4. The suit owner taps the review row on the home screen, opens "Review
   catches", and taps Approve.
5. Open "Catches". The catch shows in your list.

Tell the owner whether you scanned in person or from a shared image.

## Report a problem

Report every problem in `#v0-dry-run`. The owner replies or reacts to confirm
that each report arrived.

A report holds:

- what you did and what you expected
- what happened instead
- your phone model and OS version
- the time, with your time zone.

Never post a sign-in code, a token, an email address, or a screenshot that
shows one. Crop or cover it first.

## Delete your account

Do this only after the owner says that the dry run has ended.

1. Open the account menu and choose "Delete account".
2. Read the list of what TailTag deletes, then tap "Delete my account".
3. On an iPhone, if you signed in with Apple, Apple asks you to confirm.
   TailTag then removes itself from your Apple Account.
4. The app signs you out.
5. If you have a second dry-run account, sign in to it and delete it too.

If the app says that TailTag may still be in your Apple Account, try again. You can
also choose "Delete anyway" and follow
[Apple's steps](https://support.apple.com/en-us/102571) yourself.

## Known issues

These issues are known. You do not need to report them again:

- [#540](https://github.com/TailTag-Game/tailtag/issues/540): the app sends
  signed-in requests with no token when the token fetch fails.
- [#542](https://github.com/TailTag-Game/tailtag/issues/542): the suit detail
  screen does not show a new error banner that is off screen.
- [#543](https://github.com/TailTag-Game/tailtag/issues/543): unknown-outcome
  banners stay after later reads succeed.

## Play sessions

The owner posts each play session in `#v0-dry-run`. During the dry run, nobody
resets Development, and backend changes never deploy during a play session.
If the app stops working, report it, then wait for the owner's update.
