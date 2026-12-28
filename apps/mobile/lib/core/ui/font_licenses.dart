import "package:flutter/foundation.dart";
import "package:flutter/services.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";

/// The bundled license file of each bundled font family.
const Map<String, String> _licenseAssets = {
  TokenFontFamily.heading: "assets/fonts/figtree/OFL.txt",
  TokenFontFamily.body: "assets/fonts/k2d/OFL.txt",
};

/// Adds the bundled font licenses to the Flutter license list.
///
/// The SIL Open Font License asks for its text with each copy of a font.
/// #651 adds the screen that shows the list.
void registerFontLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final MapEntry(key: family, value: asset) in _licenseAssets.entries) {
      yield LicenseEntryWithLineBreaks([
        family,
      ], await rootBundle.loadString(asset));
    }
  });
}
