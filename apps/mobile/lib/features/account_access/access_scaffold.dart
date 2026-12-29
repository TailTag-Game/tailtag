import "dart:math" as math;

import "package:flutter/foundation.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";

/// The layout of the email screens and the code screen (#641).
///
/// The app bar has only the back arrow. The [title] is a heading in the body,
/// with [body] under it. The [footer] sits at the end of the screen, or after
/// the content when the content is taller than the screen.
class AccessScaffold extends StatelessWidget {
  /// Creates the layout.
  const new({
    required this.title,
    required this.children,
    required this.footer,
    this.body,
    super.key,
  });

  /// The heading.
  final String title;

  /// The text under the heading, or null for none.
  final String? body;

  /// The banner, the field, and the buttons.
  final List<Widget> children;

  /// The way to another screen, for example "Change email".
  final Widget footer;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final body = this.body;
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(TokenSpacing.xl),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: math.max(
                  0,
                  constraints.maxHeight - 2 * TokenSpacing.xl,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: TokenSpacing.lg,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: TokenSpacing.sm,
                        children: [
                          // The app bar has no title, so the heading names
                          // the screen, as an app bar title does.
                          Semantics(
                            header: true,
                            namesRoute:
                                defaultTargetPlatform == TargetPlatform.iOS
                                ? null
                                : true,
                            child: Text(title, style: textTheme.headlineSmall),
                          ),
                          if (body != null)
                            Text(body, style: textTheme.bodyLarge),
                        ],
                      ),
                      ...children,
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: TokenSpacing.xl),
                    child: footer,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
