import "package:tailtag_clerk/tailtag_clerk.dart";

/// The category of a token fetch that returned no token, because the native
/// session was not active.
const String missingTokenCategory = "missingToken";

/// Every category a failed token fetch can report to diagnostics (#581): the
/// Clerk bridge categories, which include `unexpected`, and
/// [missingTokenCategory]. Clerk types stay in lib/core/auth, so diagnostics
/// read the names from here.
final Set<String> tokenFetchErrorCategories = {
  for (final category in ClerkBridgeErrorCategory.values) category.name,
  missingTokenCategory,
};
