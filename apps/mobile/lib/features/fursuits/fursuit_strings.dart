import "package:material_ui/material_ui.dart";

/// The English text of the suit screens. V0 is English only.
abstract final class FursuitStrings {
  /// The home button and the list title.
  static const mySuits = "My suits";

  /// The title of the add form, and the controls that open it.
  static const registerSuit = "Add a suit";

  /// The line above the suit cards.
  static String summary(int suits, int participating, String convention) =>
      "${suitCount(suits)}, $participating participating at $convention";

  /// The line above the suit cards while no convention is selected (#653).
  static String suitCount(int suits) =>
      "$suits ${suits == 1 ? "suit" : "suits"}";

  /// The empty list title.
  static const emptyTitle = "No suits yet";

  /// The empty list body.
  static const emptyBody =
      "Add a suit to take part in conventions and get caught.";

  /// The name field label.
  static const nameLabel = "Suit name";

  /// The bio field label.
  static const bioLabel = "Bio (optional)";

  /// The helper text in the edit form when a bio is already saved.
  static const bioClearHint = "Leave blank to remove.";

  /// The photo box when the add form has no photo.
  static const addPhoto = "Add a photo";

  /// The photo button when the suit or form has a photo.
  static const changePhoto = "Change photo";

  /// The pencil on the suit screen and the title of the edit form.
  static const editSuit = "Edit suit";

  /// The overflow menu tooltip on the tag screen.
  static const moreOptions = "More options";

  /// The primary action on the suit screen that opens the TailTag display.
  static const showTailTag = "Show TailTag";

  /// The notice action on the tag screen to manage a suit that is not out.
  static const manageSuit = "Manage suit";

  /// The subtitle of the Replace tag row in the tag overflow sheet.
  static const replaceTagWarning = "Old printed and saved tags stop working.";

  /// The save button of the add form.
  static const addSuit = "Add suit";

  /// The save button of the edit form.
  static const saveChanges = "Save changes";

  /// The cancel button of a sheet or dialog.
  static const cancel = "Cancel";

  /// The banner after a create with no definite answer.
  static const createUnknownOutcome =
      "We could not confirm that your suit was saved. Check My suits before "
      "you try again.";

  /// The banner after another write with no definite answer.
  static const writeUnknownOutcome =
      "We could not confirm the change. Check the current state before you "
      "try again.";

  /// The edit form banner after the text saved and the photo failed.
  static const onlyPhotoNotSaved =
      "Your other changes are saved, but the photo did not save. Save again "
      "to send only the photo.";

  /// The edit form banner after the text saved and the photo had no definite
  /// answer.
  static const onlyPhotoUnknown =
      "Your other changes are saved, but we could not confirm the photo. "
      "Check the suit before you try again.";

  /// The edit form banner when the read after an unknown answer failed.
  static const checkFailed =
      "We could not confirm the change, and we could not check the suit. "
      "Check your connection, then check again.";

  /// The action of an edit form banner that reads the suit again. It never
  /// sends a change.
  static const checkAgain = "Check again";

  /// The banner when the API refused the token of an active session.
  static const apiAccess =
      "TailTag could not confirm your account. Try again, or sign out and "
      "sign in again.";

  /// The banner when the player profile cannot make changes.
  static const notEligible =
      "Your account cannot change suits right now. Contact TailTag staff if "
      "this looks wrong.";

  /// The detail screen text when the suit is not in the list.
  static const suitMissing = "This suit was not found.";

  /// The label of the number of catches.
  static const catches = "Catches";

  /// The label of the number of catch sessions.
  static const sessions = "Sessions";

  /// The label of the day of the newest catch session, on the suit screen.
  static const lastOut = "Last out";

  /// The label of the time of the newest catch session, on the suit card.
  static const lastSession = "Last session";

  /// What the screen reader reads for a count that the app could not read.
  static const countUnavailable = "Not available";

  /// What the screen reader reads for the last session of a suit that never
  /// had one.
  static const neverOut = "Never";

  /// The badge of a suit that does not participate.
  static const badgeNotParticipating = "Not participating";

  /// The badge of a suit that the server does not allow to participate.
  static const badgeCantParticipate = "Can't participate";

  /// The badge of a participating suit with no live session.
  static const badgeParticipating = "Participating";

  /// The badge of a suit with a live session.
  static const badgeCatchable = "Catchable";

  /// The section title on the suit screen.
  static String atConvention(String convention) => "At $convention";

  /// The participation switch title. The card title names the convention.
  static const participating = "Participating";

  /// The participation switch subtitle while it can change.
  static const participationHelp =
      "Turn this on to take part at this convention.";

  /// The session switch title.
  static const outForCatching = "Out for catching";

  /// The session switch subtitle while it can change and is off.
  static const sessionHelp = "Turn this on while you are out in your suit.";

  /// The session switch subtitle while the suit is catchable.
  static String outUntil(String time) => "Out until $time";

  /// Disabled reason: staff disabled the suit.
  static const suitDisabled = "TailTag staff disabled this suit.";

  /// Disabled reason: the convention is not open for play.
  static const conventionClosed = "This convention is not open for play.";

  /// Disabled reason: the suit does not participate.
  static const participateFirst = "Turn on participation first.";

  /// Disabled reason: the server does not allow participation now.
  static const cannotParticipate = "This suit cannot participate right now.";

  /// The note after a session timed out.
  static String sessionTimedOut(String time) =>
      "Your last session timed out at $time.";

  /// The note after staff ended a session.
  static String sessionStaffEnded(String time) =>
      "TailTag staff ended your last session at $time.";

  /// The deactivation dialog title.
  static const deactivateTitle = "Stop participating?";

  /// The deactivation dialog body.
  static const deactivateBody =
      "This also ends the catch session, so players cannot catch this suit "
      "here until you turn it on again.";

  /// The deactivation confirm button.
  static const deactivateConfirm = "Stop";

  /// The snackbar after the owner stopped a session.
  static const sessionStopped =
      "Catch session ended. Requests already sent stay for you to review.";

  /// The snackbar after the edit form saved every change.
  static const suitSaved = "Suit saved";

  /// The title of the tag screen.
  static const myTailTag = "My TailTag";

  /// The QR button on the card of suit [name]. Several cards have one, so the
  /// name tells them apart.
  static String showTagOf(String name) => "Show tag for $name";

  /// The tag screen status line of a catchable suit.
  static String outForCatchingAt(String convention) =>
      "Out for catching at $convention";

  /// The tag screen notice while no convention is selected (#653).
  static String noConventionTag(String name) =>
      "You're not at a convention, so players can't catch $name yet.";

  /// The tag screen notice of a suit that is not catchable. When the owner
  /// cannot turn catching on, the [reason] shows in place of the advice.
  static String outForCatchingOff(String name, {String? reason}) =>
      "Out for catching is off. "
      "${reason ?? "Turn it on in $name's settings so catches count."}";

  /// The share button on the tag screen.
  static const shareTagImage = "Share tag image";

  /// The print size note next to the share button.
  static const printActualSize =
      "Print at actual size: 4 × 3 in (102 × 76 mm).";

  /// The replace button and the confirm button of its dialog.
  static const replaceTag = "Replace tag";

  /// The replace dialog title.
  static const replaceTitle = "Replace this tag?";

  /// The replace dialog body.
  static const replaceBody =
      "All printed and saved copies of the old tag stop working. Your catch "
      "session keeps running.";

  /// The snackbar after a replacement.
  static const tagReplaced = "Tag replaced. Print the new one.";

  /// The banner when a lost response hid a replacement that went through.
  static const tagChanged =
      "We couldn't confirm the replacement, but your tag has changed. This is "
      "your current tag. Old copies no longer work.";

  /// The banner when a lost response hid a replacement that did not go
  /// through.
  static const tagNotReplaced =
      "Your tag wasn't replaced. Your current tag still works.";

  /// The banner when the server refused a replacement of a changed tag.
  static const tagConflict =
      "This tag changed since you opened it. This is the current tag.";

  /// The banner when the read after a lost response failed.
  static const tagCheckFailed = "We couldn't check your tag.";

  /// The revoked tag message.
  static String tagRevoked(String name) =>
      "TailTag staff turned off this tag. Old copies no longer work. Get a "
      "new tag so players can catch $name.";

  /// The button that replaces a revoked tag.
  static const getNewTag = "Get new tag";

  /// The snackbar after a new tag replaced a revoked one.
  static const newTagReady = "New tag ready";

  /// The banner when the server has no tag operations.
  static const tagsUnavailable = "Tags aren't available right now";

  /// The banner when the tag image could not be made or shared.
  static const shareFailed = "The tag image could not be shared. Try again.";

  /// The screen reader label of the QR code. It never holds the payload.
  static String qrLabel(String name) => "TailTag QR code for $name";

  /// The text wordmark on the printed badge.
  static const wordmark = "TailTag";

  /// The instruction on the printed badge.
  static const scanWithApp = "Scan with the TailTag app";

  /// The label under the scale line on the printed badge.
  static const scaleLine = "50 mm";

  /// The tag version marker on the screen and the badge.
  static String tagVersion(int version) => "Tag $version";

  /// The day of [value] in device local time. Another year also shows the
  /// year.
  static String day(BuildContext context, DateTime value, DateTime now) {
    final local = MaterialLocalizations.of(context);
    final at = value.toLocal();
    return at.year == now.toLocal().year
        ? local.formatShortMonthDay(at)
        : local.formatShortDate(at);
  }

  /// The day and the time of [value] in device local time.
  static String dayAndTime(BuildContext context, DateTime value, DateTime now) {
    return "${day(context, value, now)}, ${_clock(context, value.toLocal())}";
  }

  /// The clock time of [local], in the 12-hour or 24-hour form that the phone
  /// uses.
  static String _clock(BuildContext context, DateTime local) =>
      MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(local),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      );

  /// A time of [value] in device local time. A time on another day also
  /// shows the date.
  static String time(BuildContext context, DateTime value, DateTime now) {
    final local = MaterialLocalizations.of(context);
    final at = value.toLocal();
    final today = now.toLocal();
    final clock = _clock(context, at);
    if (at.year == today.year &&
        at.month == today.month &&
        at.day == today.day) {
      return clock;
    }
    return "${local.formatShortMonthDay(at)}, $clock";
  }
}
