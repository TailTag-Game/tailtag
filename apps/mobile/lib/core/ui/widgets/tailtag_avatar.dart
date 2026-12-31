import "package:cached_network_image/cached_network_image.dart";
import "package:flutter_cache_manager/flutter_cache_manager.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/image_cache.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";

/// Whose image an avatar shows.
enum AvatarKind {
  /// A player. The empty-name icon is a person.
  player,

  /// A fursuit. The empty-name icon is a paw.
  fursuit,
}

/// The size and shape of an avatar.
enum AvatarSize {
  /// A `size.avatar.small` circle, for list rows.
  small,

  /// A `size.avatar.large` circle, for headers.
  large,

  /// A rounded square at the full width of its parent, for previews.
  ///
  /// It has `radius.small` corners. Inside a card it sits `spacing.sm` from
  /// the card edge, so its corners follow the `radius.large` card corners.
  photo,

  /// A square at the full width of its parent, with no corners of its own.
  ///
  /// A `PhotoTile` uses it to its edges, and the tile clips the corners.
  tile,
}

/// The image of a player or a fursuit, with the image placeholder.
///
/// The avatar is excluded from semantics, because the name always shows
/// next to it.
class TailTagAvatar extends StatelessWidget {
  /// Creates an avatar.
  const new({
    required this.name,
    required this.kind,
    this.imageUrl,
    this.size = AvatarSize.small,
    super.key,
  });

  /// The display name or fursuit name. It gives the placeholder initials.
  final String name;

  /// Whether this is a player or a fursuit.
  final AvatarKind kind;

  /// The image URL from the API.
  ///
  /// The image loads through [TailTagImageCache], which keys it by the URL
  /// without its query string. So a cached image shows at once, also with a
  /// new presigned URL or an expired one.
  ///
  /// The placeholder shows while the image loads, and when the URL is null
  /// or an image with no cached copy fails. API image URLs are presigned and
  /// expire, so a failed image shows the placeholder until the screen reloads
  /// with a new URL. A new URL loads the image again, also when it joined the
  /// load of an older URL that failed.
  final String? imageUrl;

  /// The size and shape.
  final AvatarSize size;

  /// Up to two initials: the first character of the first two words.
  static String initialsOf(String name) {
    final words = name.trim().split(RegExp(r"\s+")).where((w) => w.isNotEmpty);
    return words.take(2).map((w) => w.characters.first.toUpperCase()).join();
  }

  @override
  Widget build(BuildContext context) {
    final placeholder = _Placeholder(name: name, kind: kind, size: size);
    Widget contentFor(int? cacheWidth) {
      final url = imageUrl;
      if (url == null) {
        return placeholder;
      }
      final image = ResizeImage.resizeIfNeeded(
        cacheWidth,
        null,
        CachedNetworkImageProvider(
          url,
          cacheKey: TailTagImageCache.keyFor(url),
          cacheManager: TailTagImageCache.manager,
        ),
      );
      // The image replaces the placeholder with no fade, so a cached image
      // shows with the rest of the screen.
      Widget imageWith(ImageErrorWidgetBuilder errorBuilder, {Key? key}) =>
          Image(
            key: key,
            image: image,
            fit: BoxFit.cover,
            frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
              final loaded = wasSynchronouslyLoaded || frame != null;
              return loaded ? child : placeholder;
            },
            errorBuilder: errorBuilder,
          );
      return imageWith(
        // Two URLs for one object key give equal providers, so the image
        // would not load again after a failure. A new URL gets a new image
        // state, and a cached image still shows in its first frame.
        key: ValueKey(url),
        (context, error, stackTrace) {
          // A new URL can join the load of an older URL for the same object
          // key. If the older URL failed, this URL loads once more.
          final failedUrl = error is HttpExceptionWithStatus ? error.uri : null;
          if (failedUrl == null || failedUrl == Uri.tryParse(url)) {
            return placeholder;
          }
          return imageWith((context, error, stackTrace) => placeholder);
        },
      );
    }

    final shaped = switch (size) {
      AvatarSize.small => _circle(
        contentFor(_decodeWidth(context, TokenSize.avatarSmall)),
        TokenSize.avatarSmall,
      ),
      AvatarSize.large => _circle(
        contentFor(_decodeWidth(context, TokenSize.avatarLarge)),
        TokenSize.avatarLarge,
      ),
      AvatarSize.photo || AvatarSize.tile => AspectRatio(
        aspectRatio: 1,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(
            size == AvatarSize.tile ? TokenRadius.none : TokenRadius.small,
          ),
          child: imageUrl == null
              ? placeholder
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    return contentFor(
                      width.isFinite && width > 0
                          ? _decodeWidth(context, width)
                          : null,
                    );
                  },
                ),
        ),
      ),
    };
    return ExcludeSemantics(child: shaped);
  }

  /// The width to decode an image at for a square or circle of [logicalWidth].
  ///
  /// The server stores the original photo, so an avatar must not decode a full
  /// phone photo. The image covers the square or circle, so its shorter side
  /// must reach the rendered size. Twice the rendered width keeps any image up
  /// to a 2:1 landscape shape sharp.
  int _decodeWidth(BuildContext context, double logicalWidth) {
    return (logicalWidth * 2 * MediaQuery.devicePixelRatioOf(context)).ceil();
  }

  Widget _circle(Widget child, double diameter) {
    return SizedBox.square(
      dimension: diameter,
      child: ClipOval(child: child),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const new({required this.name, required this.kind, required this.size});

  final String name;
  final AvatarKind kind;
  final AvatarSize size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final initials = TailTagAvatar.initialsOf(name);
    final style = size == AvatarSize.small
        ? textTheme.titleMedium
        : textTheme.headlineMedium;
    // Players and fursuits share one neutral pair. The icon and the name, not
    // the color, tell the kinds apart. The dark tertiaryContainer is the color
    // of a dark sheet, so a placeholder in it would not show there.
    final foreground = scheme.onSecondaryContainer;
    return ColoredBox(
      color: scheme.secondaryContainer,
      child: Center(
        child: initials.isEmpty
            ? Icon(
                kind == AvatarKind.player
                    ? Icons.person_outlined
                    : Icons.pets_outlined,
                color: foreground,
                size: TokenSize.iconMedium,
              )
            : Text(
                initials,
                style: style?.copyWith(color: foreground),
                textScaler: TextScaler.noScaling,
              ),
      ),
    );
  }
}
