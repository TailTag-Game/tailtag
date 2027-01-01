import "package:flutter/widgets.dart";

/// Whether the player asked the system for reduced motion (#577).
///
/// Android has "Remove animations" and the iPhone has "Reduce Motion".
/// Flutter reports each one in its own flag, so every animation of the app
/// reads this check and not one of the flags.
bool reducedMotionOf(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    MediaQuery.reduceMotionOf(context);
