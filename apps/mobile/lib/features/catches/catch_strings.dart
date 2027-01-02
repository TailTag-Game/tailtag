import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/catches/catch_models.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";

/// The large message of a scan result (#638 G4).
typedef ResultText = ({String title, String body});

/// The English text of the scanner, the request list, and the collection.
/// V0 is English only. The #511 refinement (G7) approved this text, and
/// #638 (G4) the text of the scan results.
abstract final class CatchStrings {
  /// The bar destinations.
  static const navHome = "Home";

  /// The bar destination and the collection title.
  static const navCatches = "Catches";

  /// The bar destination and the request list title.
  static const navRequests = "Requests";

  /// The bar destination of the suit list.
  static const navSuits = "Suits";

  /// The scan action, and the scanner title.
  static const scanTag = "Scan QR code";

  /// Why the home scan button is off.
  static String scanClosed(String convention) =>
      "Catching isn't open at $convention right now.";

  // Camera.

  /// The scanner text before the first system prompt.
  static const cameraIntro =
      "TailTag uses your camera to scan TailTags. "
      "It saves no photos from the scanner.";

  /// The button that asks for the camera.
  static const turnOnCamera = "Turn on camera";

  /// The scanner text while the camera runs.
  static const pointCamera = "Point your camera at a TailTag.";

  /// The scanner text after a refusal.
  static const cameraDenied =
      "TailTag needs camera access to scan tags. Turn it on in Settings.";

  /// The button that opens the system settings.
  static const openSettings = "Open settings";

  /// The scanner text when the camera or the code reader fails.
  static const scannerNotReady =
      "The scanner is getting ready. Try again in a moment.";

  /// The screen reader label of the camera view.
  static const viewfinderLabel =
      "Camera viewfinder. Point the camera at a TailTag.";

  /// The screen reader announcement of a valid read.
  static const tagFound = "TailTag found";

  /// The torch button labels.
  static const torchOn = "Turn on flashlight";

  /// The torch button label while the flashlight is on.
  static const torchOff = "Turn off flashlight";

  /// The scanner notice for a QR code that is not a TailTag.
  static const notATag = "This QR code isn't a TailTag.";

  // Preview and results.

  /// The confirm button of the preview.
  static String catchSuit(String name) => "Catch $name";

  /// The hint above the button that the player slides up.
  static const slideUp = "Slide up";

  /// The button that drops the preview or the result and scans again.
  static const scanAnother = "Scan another";

  /// The result after a new pending request. [date] is the last review day,
  /// or null when it is not known.
  static ResultText sent(String name, String? date) => (
    title: "Catch sent",
    body: date == null
        ? "$name's owner must approve it."
        : "$name's owner must approve it by the end of $date.",
  );

  /// The result after an automatic catch.
  static ResultText caught(String name) =>
      (title: "You caught $name!", body: "It's in your collection.");

  /// The result when a request already waits.
  static ResultText alreadyPending(String name) => (
    title: "Already sent",
    body: "You already sent a catch for $name. It's waiting for review.",
  );

  /// The result when the suit is already in the collection.
  static ResultText alreadyCaught(String name) => (
    title: "Already caught",
    body: "You already caught $name at this convention.",
  );

  /// The neutral refusal. It also covers a block, so it must not say why.
  static const ResultText unavailable = (
    title: "Not available",
    body: "This TailTag can't be caught right now.",
  );

  /// The result of a scan of the player's own suit.
  static const ResultText ownSuit = (
    title: "This is your own suit",
    body: "Scan another player's TailTag.",
  );

  /// Why the player cannot catch or withdraw at the convention.
  static const ineligible = "You can't catch at this convention right now.";

  /// The result when the player cannot catch at the convention.
  static const ResultText ineligibleResult = (
    title: "You can't catch here",
    body: ineligible,
  );

  /// The result when the review window is closed or has no time zone.
  static ResultText closed(String convention) =>
      (title: "Catching is closed", body: "Catching is closed at $convention.");

  /// The result of a cooldown or the per-player limit.
  static ResultText wait(int seconds) {
    final minutes = seconds ~/ 60;
    final rest = (seconds % 60).toString().padLeft(2, "0");
    return (title: "Please wait", body: "You can try again in $minutes:$rest.");
  }

  /// The result of a submission with no definite answer.
  static const ResultText unknown = (
    title: "Catch not confirmed",
    body:
        "Check your connection, then check again. You can also check "
        "Requests and Catches.",
  );

  /// The button that sends the same submission again.
  static const checkAgain = "Check again";

  /// The result when the server has no catch flow.
  static const ResultText serviceOff = (
    title: "Catching is off",
    body: "Catching isn't available right now.",
  );

  /// The result when the server selection differs from the home.
  static const ResultText conventionChanged = (
    title: "Your convention changed",
    body: "We've updated your home.",
  );

  /// The result of any other failure, with its generic error text.
  static ResultText failed(String message) =>
      (title: "Something went wrong", body: message);

  /// The button that closes the scanner after a convention change.
  static const backToHome = "Back to home";

  /// The button that opens the sent requests.
  static const viewRequests = "View requests";

  /// The button that opens the collection.
  static const viewCatches = "View catches";

  // Request list.

  /// The tab of the requests on the player's suits.
  static const requestsReceived = "Received";

  /// The tab of the requests that the player sent.
  static const requestsSent = "Sent";

  /// The group of sent requests that wait for the owner.
  static const waitingGroup = "Waiting for review";

  /// The group of the other requests, sent or received.
  static const reviewedGroup = "Reviewed";

  /// The empty request list.
  static const requestsEmpty = "No catch requests yet.";

  /// The empty request list body.
  static const requestsEmptyBody = "Scan a TailTag to send one.";

  /// The header of a convention that the app could not read.
  static const otherConvention = "Another convention";

  /// The deadline line of a request group.
  static String reviewUntil(String when) =>
      "Owners can review until the end of $when";

  /// The deadline line when only the instant is known.
  static String reviewUntilInstant(String when) =>
      "Owners can review until $when";

  /// The name of a suit that the server no longer shows (#567 AC28).
  static const unavailableSuit = "Unavailable suit";

  /// The request state labels.
  static String stateLabel(CatchRequestState state) => switch (state) {
    CatchRequestState.pending => "Pending",
    CatchRequestState.approved => "Caught",
    CatchRequestState.declined => "Not accepted",
    CatchRequestState.withdrawn => "Withdrawn",
    CatchRequestState.unavailable => "No longer available",
  };

  /// The withdraw button and the dialog's confirm button.
  static const withdraw = "Withdraw";

  /// The screen reader label of the withdraw button of [suit], or of a suit
  /// that the server no longer shows.
  static String withdrawFor(String? suit) =>
      "Withdraw your catch of ${suit ?? "an unavailable suit"}";

  /// The withdraw dialog title.
  static const withdrawTitle = "Withdraw this catch?";

  /// The withdraw dialog body.
  static const withdrawBody = "The owner won't see it anymore.";

  /// The dialog's cancel button.
  static const cancel = "Cancel";

  /// The snackbar after a withdrawal.
  static const withdrawn = "Catch withdrawn.";

  /// The banner when another action changed the request first.
  static const requestChanged =
      "This request changed. This is its current state.";

  /// The banner when the request is gone.
  static const requestGone = "This request is no longer available.";

  /// The banner after a withdrawal with no definite answer.
  static const withdrawUnknown =
      "We couldn't confirm the withdrawal. This is the current state.";

  /// The request list without the catch flow on the server.
  static const requestsOff = "Catch requests aren't available right now.";

  // Collection.

  /// The filter chip for every convention.
  static const allConventions = "All";

  /// The number of catches for the selected filter.
  static String catchCount(int count) =>
      count == 1 ? "1 catch" : "$count catches";

  /// The number of catches while the app does not have it.
  static const catchCountDash = "\u2013 catches";

  /// What the screen reader reads then. [reason] says why, for example
  /// "Loading".
  static String countMissing(String reason) => "Catches, $reason";

  /// The end of the collection when the next page did not load.
  static const moreCatchesFailed = "More catches didn't load.";

  /// The floating button that opens the scanner. The screen reader reads
  /// [scanTag].
  static const scan = "Scan";

  /// The empty collection.
  static const catchesEmpty = "No catches yet.";

  /// The body of an empty collection and an empty Sent list while no
  /// convention is selected (#653).
  static const chooseConventionFirst =
      "Choose a convention on Home to start catching.";

  /// The empty collection body.
  static const catchesEmptyBody = "Scan a TailTag to catch a suit.";

  // Dates.

  /// The last review day in the convention's own calendar: the day before
  /// the local deadline date, such as "Tue, Jan 19". With no local date,
  /// [deadlineAt] in device time.
  static String reviewEnd(
    BuildContext context, {
    required Convention? convention,
    required DateTime deadlineAt,
  }) {
    final localizations = MaterialLocalizations.of(context);
    final local = convention?.reviewDeadlineLocalDate;
    if (local != null) {
      final lastDay = DateTime(local.year, local.month, local.day - 1);
      return localizations.formatMediumDate(lastDay);
    }
    return instant(context, deadlineAt);
  }

  /// [time] in device time, as a date and a time.
  static String instant(BuildContext context, DateTime time) {
    final localizations = MaterialLocalizations.of(context);
    final local = time.toLocal();
    final clock = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return "${localizations.formatMediumDate(local)}, $clock";
  }
}
