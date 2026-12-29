import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";

/// A fursuit in a grid or a row of photos: a square photo to the edges of the
/// tile, the name, and one detail.
///
/// The tile takes its width from its parent and grows taller with its text, so
/// the parent must not fix the height.
/// While the photo loads and when there is none, it shows the initials.
class PhotoTile extends StatelessWidget {
  /// Creates a tile for a fursuit.
  const new({
    required this.name,
    this.detail,
    this.imageUrl,
    this.menu,
    this.onTap,
    super.key,
  }) : _available = true;

  /// Creates a tile for a fursuit that is no longer available.
  ///
  /// [name] says so, for example "Unavailable suit". The tile shows the paw
  /// icon in place of a photo or initials, and it takes no press.
  const new unavailable({required this.name, this.detail, super.key})
    : _available = false,
      imageUrl = null,
      menu = null,
      onTap = null;

  /// The fursuit name. It wraps to two lines and then ends with an ellipsis.
  final String name;

  /// One detail, for example the catch time.
  final String? detail;

  /// The photo URL from the API.
  final String? imageUrl;

  /// An optional menu button, for example to report the fursuit.
  final Widget? menu;

  /// Opens the fursuit. When null, the tile takes no press.
  final VoidCallback? onTap;

  final bool _available;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detail = this.detail;
    final menu = this.menu;
    final onTap = this.onTap;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TailTagAvatar(
          // An empty name gives the paw icon.
          name: _available ? name : "",
          kind: AvatarKind.fursuit,
          imageUrl: imageUrl,
          size: AvatarSize.tile,
        ),
        ConstrainedBox(
          // Room for the menu button, which sits on top.
          constraints: BoxConstraints(
            minHeight: menu == null ? 0 : TokenSize.minTarget,
          ),
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              start: TokenSpacing.md,
              end: menu == null ? TokenSpacing.md : TokenSize.minTarget,
              top: TokenSpacing.sm,
              bottom: TokenSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: TokenSpacing.xs,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
                if (detail != null)
                  Text(
                    detail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    return FocusRing(
      placement: FocusRingPlacement.outside,
      child: Card(
        child: Stack(
          // A tile that its parent stretches takes a press on its whole area.
          fit: StackFit.passthrough,
          children: [
            // One semantics node joins the name, the detail, and the press.
            MergeSemantics(
              child: onTap == null
                  ? content
                  : Semantics(
                      button: true,
                      child: InkWell(onTap: onTap, child: content),
                    ),
            ),
            if (menu != null)
              PositionedDirectional(
                end: 0,
                bottom: 0,
                // Its own focus parent, so the ring of the tile does not show
                // while the menu button has focus.
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  includeSemantics: false,
                  child: menu,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
