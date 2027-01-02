# TailTag shared components

This file defines the shared components for the TailTag app. They follow the v1 design. A shared component is a user interface part that more than one screen uses, such as a button or a list row. The [showcase](../../apps/mobile/lib/core/ui/README.md#showcase) shows each component in its states. The [parity review](parity-review.md) records how the code matches this file.

This file uses the design tokens in [`tokens.json`](tokens.json) and [`tokens.dark.json`](tokens.dark.json). A design token is a named design value, such as a color or a spacing step. The [design README](README.md) explains each token group. This file names tokens, for example `color.scheme.primary`, but it does not repeat their values.

## How to use this file

### Source of truth and changes

The current approved definition is the version of this file on `main`.

To add or change a component:

1. Open one pull request that changes this file.
2. If the change needs a new or changed token, change `tokens.json` and the design README in the same pull request.
3. A new component must name at least two screens that use it, and its flows from [V0 flows](#v0-flows). [Tabs](#tabs) are the one exception. If no flow needs a component, it does not go in this file.
4. The project owner approves and merges the pull request.

gtrotsuka and RadiantCyrus can review a change before or after the merge. If a designer raises a concern after the merge, a new pull request revises or reverts the change.

### Material first

Each component is a Material 3 widget that ships with Flutter. #139 styles it through a `ThemeData` component theme, for example `FilledButtonThemeData`. TailTag status colors go in a `ThemeExtension`. Spacing, radii, sizes, and elevations are Dart constants, so widgets can use them in `const` values.

Material does not have these parts, or a theme cannot style them. Only these eleven are TailTag widgets:

1. The [avatar](#avatar) with its image placeholder
2. The [empty state](#empty-state)
3. The [status banner](#status-banner)
4. The [button](#button), for its variants and its loading state
5. The [badge](#badge), because the chip theme cannot style a badge apart from a filter chip
6. The [text field](#text-field), because a theme cannot put the label above the box
7. The [section header](#section-header)
8. The [grouped list card](#grouped-list-card)
9. The [photo tile](#photo-tile)
10. The [tabs](#tabs), for the focus ring and the scroll at large text
11. The [stat](#stat)

Two helpers go with the list row and the other controls that Material cannot style. `RowIcon` is the round icon of a [list row](#list-row). `FocusRing` draws the focus ring that a theme cannot add. See [Focus ring](#focus-ring).

### Component section template

Each component section has the same headings:

| Heading | Contents |
|---------|----------|
| Use | When to use the component, and the flows that use it |
| Do not use | Cases where another component fits better |
| Flutter widget | The Material widget, its theme class, and any TailTag widget |
| Content limits | Text length, line limits, and the number of items |
| Variants | The visual versions of the component |
| States | A table with one row for each state |
| Accessibility | Semantics, touch target, focus, and text scale |
| Tokens | The tokens that the component uses |

The states table always has six rows: normal, pressed, focused, disabled, loading, and error. A row that does not apply says "Not applicable". Some components add a selected row.

### Shared state rules

These rules apply to every component unless its section says otherwise.

- Pressed: the Material pressed state layer shows over the component. A state layer is a see-through overlay in the content color.
- Focused: keyboard, switch access, and screen reader focus use this state. The look depends on the component:
  - Buttons, icon buttons, chips, list rows, tappable cards, switch rows, navigation destinations, and tabs show a [focus ring](#focus-ring).
  - Text fields show a thicker `color.scheme.primary` border.
- Disabled: the component uses the Material disabled colors, which are `color.scheme.onSurface` at reduced opacity. WCAG does not set a contrast minimum for disabled controls. A disabled control must not be the only way to explain why an action is not available.

### Focus ring

The ring color follows the [focus rule](README.md#accessibility) in the design README. The ring is `size.focusRing.width` wide.

| Control | Where the ring sits | What draws it |
|---------|---------------------|---------------|
| Button, icon button, chip | `size.focusRing.gap` outside the edge | The theme |
| Tappable card | `size.focusRing.gap` outside the edge, with `radius.large` corners | `FocusRing` |
| List row, switch row, navigation destination | Inside the edge, with `radius.large` corners | `FocusRing` |
| Tab | Around the label, inside the tab, with `radius.large` corners | `FocusRing.withinControl`, which `TailTagTabs` uses |

- The gap keeps a `color.scheme.primary` ring visible next to a primary or destructive fill, so every button variant uses the same ring color.
- A row reaches the edge of its card, sheet, or screen, which cuts off an outer ring. So the ring of a row sits inside.
- The ring shows for keyboard and switch access. A touch shows no ring.
- If a tappable card has a menu button, each one shows only its own ring.
- Each list row, card, switch row, and navigation destination that a player can press sits in a `FocusRing`. A row with a checkbox or a radio button is also a list row. `test/core/ui/focus_ring_test.dart` checks this.

## Visual direction

The components share a quiet look with one accent, the blue of the logo. Screens and cards are soft white or near-black, and only the parts that a player can press or select are blue. So the photos of the suits still bring most of the color. The main action has the strongest contrast on the screen, so it shows from a distance.

### Where players use the app

- Players use TailTag in crowded convention halls, hotel lobbies, and dim event rooms.
- They often hold the phone in one hand and look at it for a few seconds at a time.
- A fursuiter can use the app in fursuit paws, with limited vision through the head. Fursuiters use the activation, catch session, and tag flows (F5 to F7).

So controls are large, states show from a distance, and color is never the only signal.

### Rules

| Topic | Rule |
|-------|------|
| Size | A control that the player presses fills `size.minTarget` with its visible shape, not only with an invisible touch area. A button is at least `size.minTarget` high. |
| Shape | A pill (stadium shape) means "press me". Buttons, chips, the switch, and the navigation bar indicator are pills. Containers have rounded corners, and a larger container has a larger radius: badges `radius.small`, text fields `radius.medium`, cards and banners `radius.large`, dialogs and sheets `radius.extraLarge`. |
| Surfaces | The screen is `color.scheme.surface`. A raised surface is `color.scheme.surfaceContainerLowest`, which is white, in light and `color.scheme.surfaceContainerHigh` in dark. Cards, dialogs, and bottom sheets use it. Text fields, unselected chips, and bars use `color.scheme.surfaceContainer` in both themes. |
| Color | Blue marks a press or a selection, and gray marks decoration. `color.scheme.primary` owns the main action, links, and the focus ring. It is the logo blue in light and the pale blue of the claws in dark. The secondary button is tonal, in `color.scheme.primaryContainer`, with a thin `color.scheme.outline` edge. A selected chip or navigation destination has a `color.scheme.primaryContainer` fill with `color.scheme.primary` text and icons. A check mark or a bold label is the cue that does not depend on color. Icon circles and image placeholders are gray, in `color.scheme.secondaryContainer`. Status colors appear only in badges, banners, and the icon of a scan result. |
| Type | Headings and titles use the heading font, and body text and labels use the body font. Button labels use `typography.labelLarge`. List row titles use `typography.bodyLarge`, so a bold heading leads its rows. Card titles use `typography.titleLarge`. Empty state titles use `typography.titleMedium`. The styles `typography.headlineSmall`, `typography.titleLarge`, and `typography.titleMedium` have weight 700 in `tokens.json`. Four parts change the weight of their style. The [top app bar](#top-app-bar) title and the [dialog](#dialog) title have weight 400. The label of a selected [navigation destination](#bottom-navigation-bar) and the labels of [tabs](#tabs) have weight 700. Other text uses the token styles only. |
| Depth | Cards use `elevation.level1`. The shadow uses `color.scheme.shadow` in both themes. A shadow is hard to see on a dark screen, so dark cards rely on tonal surface lift. Other parts are flat until content scrolls under them. |
| Motion | Components use the Material default motion. The exceptions are the slide of the catch button and the animation of a new catch ([#577](https://github.com/TailTag-Game/tailtag/issues/577)). The animation plays only after the server answers. Reduced motion means "Remove animations" on Android or "Reduce Motion" on the iPhone. It turns off the animation, and other parts jump to their end state. Flutter reports the two settings in two flags, so code reads `reducedMotionOf` and not one flag. |

The design README [Shape](README.md#shape) table and [image placeholders](README.md#image-placeholders) follow these rules.

## V0 flows

These flows are the known consumers of the components. Each component names its flows by ID. The flows come from the V0 API, because no product screen issue exists yet. The [Wave 2](../development/wave-2-participation-validation.md) and [Wave 3](../development/wave-3-catching-validation.md) validation docs prove these flows end to end.

| ID | Flow | What the player does | API paths |
|----|------|----------------------|-----------|
| F1 | Sign-in | Signs in with an email code through Clerk. The app then loads the TailTag user. | Clerk sign-in, then `GET /api/me/` |
| F2 | Profile | Sets a display name and handle, and adds or removes an avatar photo. | `GET`, `PUT`, and `PATCH /api/profile/`. `PUT` and `DELETE /api/profile/avatar/` |
| F3 | Conventions | Browses conventions, enrolls in one, and picks the active convention. | `GET /api/conventions/`. `GET /api/conventions/{id}/`. `GET` and `POST /api/conventions/enrollments/`. `GET` and `PUT /api/conventions/active/` |
| F4 | Fursuits | Creates and edits a fursuit, adds its photo, and sees its counts. | `GET` and `POST /api/fursuits/`. `GET` and `PATCH /api/fursuits/{id}/`. `PUT /api/fursuits/{id}/photo/`. `GET /api/fursuits/stats/` |
| F5 | Activation | Turns a fursuit on or off for a convention. | `GET /api/conventions/{convention_id}/fursuit-activations/`. `PUT /api/conventions/{convention_id}/fursuit-activations/{fursuit_id}/` |
| F6 | Catch session | Marks a fursuit as out and catchable, or not. | `PUT /api/conventions/{convention_id}/fursuit-activations/{fursuit_id}/catch-session/` |
| F7 | Tag | Shows the fursuit tag as a QR code, shares a tag image to print, and replaces the tag. | `GET /api/fursuits/{fursuit_id}/tag/`. `POST /api/fursuits/{fursuit_id}/tag/replace/` |
| F8 | Catch | Scans a TailTag, sees a preview of the fursuit, and confirms a catch attempt. The owner approves it, or automatic approval makes the catch. | `POST /api/catches/preview/`. `POST /api/catches/requests/` |
| F9 | Catch history | Sees the fursuits that the player caught, and filters them by convention. | `GET /api/catches/`, with an optional `convention_id` |
| F10 | Catch requests | Follows the player's own catch requests in every open review window, and withdraws a pending one. | `GET /api/catches/requests/`. `POST /api/catches/requests/{id}/withdraw/` |
| F11 | Catch review | Reviews catch requests on the player's own suits in every open review window. Approves, declines, declines and blocks, undoes a decline, restores a decline, and removes a block. Sets the approval mode of a suit. | `GET /api/catches/incoming-requests/`. `GET /api/catches/incoming-requests/summary/`. `POST /api/catches/incoming-requests/{id}/approve/`, `decline/`, `undo-decline/`, and `restore/`. `DELETE /api/catches/incoming-requests/{id}/block/`. `PATCH /api/fursuits/{id}/` for the approval mode |

## Inventory

The inventory has these components and no others.

| Component | Flutter widget | TailTag widget | Flows |
|-----------|----------------|----------------|-------|
| [Button](#button) | `FilledButton`, `TextButton` | Yes: variants and loading state | F1 to F8, F10, F11 |
| [Icon button](#icon-button) | `IconButton` | No | F2, F4 |
| [Text field](#text-field) | `TextField` in a `FormField` | Yes: the label above the box | F1, F2, F4 |
| [Section header](#section-header) | None | Yes | F1, F3, F9 to F11 |
| [Card](#card) | `Card` | No | F3, F4, F7, F8, F11 |
| [List row](#list-row) | `ListTile` | No | F2 to F5, F9 to F11 |
| [Grouped list card](#grouped-list-card) | `Card` | Yes: the dividers and the title | F1, F5, F6, F11 |
| [Photo tile](#photo-tile) | `Card` | Yes | F4, F9 |
| [Stat](#stat) | `Card` for the boxed variant | Yes | F4 |
| [Avatar](#avatar) | `ClipOval`, `ClipRRect`, and `Image` with the cached image provider | Yes | F2, F4, F8 to F11 |
| [Badge](#badge) | `Chip` | Yes | F3, F5, F6, F8, F10, F11 |
| [Chip](#chip) | `FilterChip` | No | F9 |
| [Dialog](#dialog) | `AlertDialog` | No | F5, F7, F10 |
| [Bottom sheet](#bottom-sheet) | `showModalBottomSheet` | No | F2, F3, F4, F11 |
| [Snackbar](#snackbar) | `SnackBar` | No | F2, F4, F6, F7, F10, F11 |
| [Switch](#switch) | `SwitchListTile` | No | F5, F6, F11 |
| [Loading indicator](#loading-indicator) | `CircularProgressIndicator`, `RefreshIndicator` | No | F1 to F11 |
| [Empty state](#empty-state) | None | Yes | F3, F4, F5, F9 to F11 |
| [Status banner](#status-banner) | None | Yes | F1 to F11 |
| [Top app bar](#top-app-bar) | `AppBar` | No | F1 to F11 |
| [Bottom navigation bar](#bottom-navigation-bar) | `NavigationBar` | No | F3 to F11 |
| [Tabs](#tabs) | `TabBar` | Yes: the focus ring and the scroll at large text | F10, F11 |
| [Count badge](#count-badge) | `Badge` | No | F11 |

### Feature-owned parts

These parts are not shared components. The feature that uses them owns them, because each one has one consumer.

| Part | Owner flow | Reason |
|------|------------|--------|
| QR code display | F7 | One consumer. It draws the code with `barcode_widget`. |
| QR scanner view | F8 | One consumer. It reads codes with `mobile_scanner` and asks for the camera with `permission_handler`. It has its own camera permission screens. A square frame of four corners in `color.scheme.primaryFixed` marks the center, and a soft `color.scheme.scrim` layer covers the picture around it. The hint is at the top, and the round flashlight button is at the bottom. The camera picture has no theme, so the frame has the same color in both themes. The top bar shows "Scan QR code" only while the camera screen shows. |
| Scan preview | F8 | Only the scanner uses it. It shows the large suit photo, the name with the three-dot menu, the convention, and the bio. "Catch {name}" and "Scan another" stay in place below the content while it scrolls, so the slide of the [catch button](#catch-button) stays apart from the scroll. In landscape, the buttons sit side by side. Above a text scale of 1.3, the buttons scroll with the content. |
| Catch button | F8 | Only the scan preview uses it. The player slides a primary [button](#button) up to send a catch. See [Catch button](#catch-button). |
| Photo picker field | F2, F4 | `pickPhoto` in `lib/core/fursuits/` shows the photo [bottom sheet](#bottom-sheet), the device picker, and the in-app crop screen (`PhotoCropScreen`) for suit photos and the player avatar. Profile photos use a 1:1 circular mask, and suit photos use a 1:1 rounded-square mask with `radius.small` corners. Each feature builds its field from an [avatar](#avatar) and a [button](#button). In F4, the add form first shows a full-width card with a camera icon and "Add a photo". After a pick, and in the edit form, the photo shows in a circle above a "Change photo" text button. In F2, the onboarding form has an optional avatar control, and the avatar screen has Choose photo and Remove photo. |
| Google button | F1 | One consumer. Google's [branding guidelines](https://developers.google.com/identity/branding-guidelines) set its logo, text, colors, and padding, so it does not follow the [button](#button) colors. It keeps the pill shape and `size.minTarget`. |
| Convention card on home | F3 | Only the home uses it. It is a [card](#card) with the status [badge](#badge), the name, the dates, the day bar, three plain [stats](#stat), and the text button "Change convention". The stats are "Catches", "Participating", and "To review", all at the active convention. "To review" does not show when the server has no catch review. |
| Card on home with no convention | F3 | Only the home of a player with no selected convention uses it. It is an [empty state](#empty-state) with the title "You're not at a convention", the text "Choose one to catch suits and take part with your own.", and the primary [button](#button) "Choose a convention". The home shows nothing else, except a [status banner](#status-banner) when a refresh fails. |
| Day bar on home | F3 | Only the convention card uses it. It is a `typography.labelLarge` line, for example "Day 2 of 4", above a progress bar `spacing.sm` high. The bar has a `color.scheme.primary` fill on a `color.scheme.outlineVariant` track, and semantics exclude it. It shows only for an active convention with a time zone, from its first day to its last day. |
| QR buttons on home | F3, F7, F8 | A primary [button](#button) "Scan QR code" above a secondary button "Show QR code". When catching is not open, the scan button is off, and the reason shows below it. |
| Tile row on home | F3, F4, F9 | "Recent catches" and "My suits" each show up to 10 [photo tiles](#photo-tile) in a row that scrolls sideways. Two full tiles and a part of the next one show. Above a text scale of 1.3, one full tile and a part of the next one show. A row that did not load shows a card with a short message and "Try again" in its place, and no status banner. |
| Convention icon in the picker | F3 | Only the picker uses it. It is a calendar icon in a rounded square of `size.avatar.small` with `radius.small` corners, in the colors of a row icon. |
| Large centered message | F8 | Only the scan result uses it. It has a picture, a `typography.headlineSmall` title, and a `typography.bodyLarge` body in `color.scheme.onSurfaceVariant`, all in the center. A sent or caught suit has its large [avatar](#avatar) and the status [badge](#badge) of a request. Each other result has a status icon in a circle of `size.icon.large`. A refusal uses the warning colors, and only a failure uses the error colors. The message is one live region for the screen reader. The buttons stay in place below it, as on the scan preview. A new "Catch sent" or "You caught {name}!" has the [new catch animation](#new-catch-animation). |
| Catch detail | F9 | One screen, which the catch list and home open. It covers the navigation bar. The suit photo is a square with `radius.large` corners, and it is never taller than the screen. The name and the catch time sit over the lower part of the photo, in white on a black layer of 60%. White on that layer is at least 5.74:1 on any photo. Above a text scale of 1.3, on a photo smaller than 240 px in landscape, and when a name does not fit on the photo, both texts move below the photo. The convention and the bio are below the photo, and the three-dot menu in the top bar has the report action. When the suit is no longer available, the screen shows the paw icon and "Unavailable suit", with no name, photo, bio, or menu. |
| Catch count card | F9 | Only the catch list uses it. It is a [card](#card) above the grid with the number of catches for the selected filter, for example "12 catches". A missing count shows a dash, and the screen reader reads why it is missing. At zero, the card does not show. |
| Floating "Scan" button | F9 | Only the catch list has a floating action button. It is a primary [button](#button) with `elevation.level3`. Its label is "Scan", and the screen reader reads "Scan QR code". It does not show when catching is closed or the list is empty. The list has space at its end, so the button covers no part of the last row. |
| End of the catch list | F9 | A next page that did not load shows a card with a short message and "Try again" after the last tile. The button loads only that page. |
| Request card with its buttons | F10, F11 | Only requests and the review list of a suit use it. It is a [card](#card) with the suit [avatar](#avatar), a `typography.titleMedium` title, and `typography.bodyMedium` lines in `color.scheme.onSurfaceVariant`. The status [badge](#badge) sits below them. A waiting request has a warning badge with a clock. An approved request has a success badge with a check. A declined request has an error badge with a cross. A withdrawn or unavailable request has a neutral badge with its own icon. A blocked player adds a second warning badge, "Blocked". "Decline" and "Approve" have equal widths and a `spacing.lg` gap, because fursuiters press them in paws. Above a text scale of 1.3, they stack in the same order. "Restore", "Remove block", and "Withdraw" are secondary [buttons](#button) at the end of the card. The three-dot menu has the report action. A double press on the dots only closes the menu, because an item ignores a press in the first 500 ms. For the owner, it can also have the block action with its help text, on a waiting or declined request. The list builds one card at a time, because it can be long, so the cards do not sit in a [grouped list card](#grouped-list-card). |
| Suit card | F4, F5, F7 | Only the suit list uses it. It is a tappable [card](#card) with a small [avatar](#avatar), the name, and the status [badge](#badge). Below a divider it has two plain [stats](#stat), "Catches" and "Last session". Its QR button is an [icon button](#icon-button) with a round `color.scheme.primaryContainer` fill of `size.minTarget`, and its tooltip names the suit. Above a text scale of 1.3, the QR button moves below the name. A suit that staff disabled has no QR button. |
| Add card | F4 | Only the suit list uses it. It is a tappable [card](#card) after the last suit card, with a plus in a `RowIcon` in the center and "Add a suit" below it. The "Add a photo" card of the add form has the same layout. An empty list shows the [empty state](#empty-state) and no add card. |
| Session note | F6 | Only the suit detail uses it. It says why the last catch session ended without the owner. It is a box in `color.scheme.surfaceContainerHighest` with `radius.medium` corners and a clock icon. It sits below the "Out for catching" row, with no divider between them. |
| QR code card | F7 | Only the TailTag screen uses it. It is a [card](#card) in pure white in both themes, and it holds only the QR code in black. Scanners need this contrast, so the card does not use a color role. The name and the tag version are below it. |
| Small group labels in the account sheet | F2 | One consumer. The labels "Account" and "About" use `typography.labelMedium` in `color.scheme.onSurfaceVariant`, and they line up with the row icons. The screen reader reads each label as a header. |
| Apple button | F1 | One consumer, on iOS only. The system `ASAuthorizationAppleIDButton` draws it in a platform view, so Apple's [guidelines](https://developer.apple.com/design/human-interface-guidelines/sign-in-with-apple) set its logo, text, and colors. It keeps the pill shape and `size.minTarget`, scaled by the text scale. |

#### Catch button

`CatchSlide` in `lib/features/catches/` is the "Catch {name}" button of the scan preview ([#577](https://github.com/TailTag-Game/tailtag/issues/577)). It has an up arrow in the button and a `typography.labelMedium` "Slide up" hint above it. Nothing moves until the player touches it.

| Part | Value |
|------|-------|
| Travel | 96 px up, over the content |
| Release point | 80% of the travel |
| Return | 200 ms |
| Haptic at the release point | Light tick |

- A release at the release point or higher sends the catch. A lower release returns the button and sends nothing. An interrupted slide, for example by a phone call, also sends nothing.
- While the server answers, the button stays at the top and takes no input. It shows the loading state of a [button](#button).
- A tap sends nothing. It shows a plain "Catch {name}" button in the same place, and a tap on that button sends the catch. So a player who cannot slide has another way. The plain button ignores a tap in the first 500 ms.
- Above a text scale of 1.3, the plain button always shows, because the slide and the scroll are the same gesture there. It needs one tap and has no wait.
- A screen reader, a switch, and a keyboard see one button, "Catch {name}". One activation sends the catch. They do not read the hint.

#### New catch animation

`CatchCelebration` in `lib/features/catches/` animates the result of a new request or catch ([#577](https://github.com/TailTag-Game/tailtag/issues/577)).

- The suit photo rises `spacing.xxxl` into place, a `color.scheme.primary` ring draws around it, and the badge pops in. This takes 600 ms.
- A catch that needs no approval also has paw prints that fly out from the photo. They are gone after 900 ms. A sent request has no paw prints.
- The phone gives the success haptic of the system. Android 10 and older have no such haptic.
- The text, the buttons, and the screen reader message are complete in the first frame.
- With reduced motion, the end state shows at once with no paw prints. The haptics stay.
- A repeat of an earlier request or catch, a refusal, and a failure have no animation and no haptic.

### Not in the inventory

No flow needs these parts as a shared component. A later change can add one with the [change process](#source-of-truth-and-changes).

- Skeletons. The design uses the [loading indicator](#loading-indicator) only.
- A navigation drawer.
- Checkboxes, radio buttons, sliders, date pickers, search bars, and carousels.

## Shared rules

### Loading

- Given a wait is longer than 500 ms, a [loading indicator](#loading-indicator) shows. Given a wait is shorter, no loading indicator shows. This stops a flash on a fast response.
- The design has no skeletons.
- Every loading state has visible text or a screen reader label, for example "Loading catches". No loading state uses only motion.
- The 500 ms delay is a rule, not a separate component. `DelayedVisibility` in `apps/mobile/lib/core/ui/` holds its shared code.

### Forms and validation

- Given a form, when the player submits it the first time, then each field validates.
- After the first submit, each field validates again as the player types.
- No field shows an error before the first submit.
- The submit button stays enabled when the form has errors. A submit shows the errors.
- Client checks match the server limits in [Names and long text](#names-and-long-text).

### Server errors

The app keeps the server error `code` but never the server `detail` text. So the app writes all text that a player reads, except profile field errors.

- Given a server error with a known `code`, the feature shows its own text on the field or in a [status banner](#status-banner).
- Given an unknown `code`, or a field error with no `code`, a status banner shows the unknown error text from [Generic error text](#generic-error-text).
- Fursuit field errors from the server have no `code`. The client checks prevent most of them.
- Profile `handle` and `display_name` errors from the server also have no `code`. The first server message shows under the matching field. When the player edits that field, its server message clears. Other profile `400` errors show the unknown error text in a status banner.
- Convention entry `400` and `404` responses have a field error with no `code`. They have no field to sit under. The picker shows its own entry-failed text in a status banner, not the server message.

### Generic error text

The [status banner](#status-banner) uses this text for errors that every flow can get. Features write all other text.

| Failure | Mobile failure type | Banner text | Action |
|---------|---------------------|-------------|--------|
| No connection | `ApiConnectivityFailure` | "No internet connection. Check your connection, then try again." | "Try again" |
| Timeout | `ApiTimeoutFailure` | "The server is taking too long to answer. Try again." | "Try again" |
| Unknown error | `ApiServerFailure`, `ApiUnexpectedFailure`, an unknown `code`, or a field error with no `code` | "Something went wrong. Try again." | "Try again" |

These failures do not use a generic banner:

- `ApiCancelledFailure` shows nothing, because the app cancelled the request.
- `ApiUnauthenticatedFailure` sends the player to sign-in. The auth flow owns it.
- `ApiPermissionFailure`, `ApiNotFoundFailure`, `ApiConflictFailure`, and `ApiValidationFailure` with a known `code` get feature text.

### Names and long text

| Place | Rule |
|-------|------|
| List rows and cards | A name wraps to two lines and then ends with an ellipsis. |
| Detail screens | The full name shows. It wraps with no line limit. |
| Top app bar title | One line, then an ellipsis. The full name shows in the screen body. A fixed title, such as "Requests", must fit at 200% text scale on a screen 360 px wide. |
| Any text at 200% text scale | Rows and cards grow taller. They do not clip text. |

Text fields show a character counter at the server limit:

| Field | Limit |
|-------|-------|
| Display name | 50 characters |
| Fursuit name | 50 characters |
| Fursuit bio | 300 characters |
| Handle | 32 characters |

A convention name can have up to 255 characters. The app shows it but does not edit it.

### Focus order

- A screen with a [bottom navigation bar](#bottom-navigation-bar) puts its body and the bar in two separate focus groups. In Flutter, wrap the body and the bar each in a `FocusTraversalGroup`.
- Tab then visits the whole body before the bar. Without the groups, Flutter sorts focus in reading order, so Tab moves from the visible content to the bar and then back to the content below it.
- The app shell in `apps/mobile/lib/app/router.dart` does this for the four sections.

### Confirmation

- A confirmation [dialog](#dialog) shows only before these three actions.
  - Tag replacement (F7). It makes every printed and saved copy of the old tag stop working for good.
  - Fursuit deactivation at a convention (F5). It ends the catch session, so players cannot catch the fursuit there until the owner turns it on again.
  - Withdrawal of a catch request (F10). The player cannot undo it.
- The confirm button uses the destructive [button](#button) variant.
- Other actions run at once and show a [snackbar](#snackbar). For example, ending a catch session runs at once, because the player can start it again.
- Dialogs are for decisions. Bottom sheets are for choices and short forms.

### Platform look

- Components use the Material look on Android and iOS. For example, the top app bar title starts at the leading edge on both platforms.
- Status icons are outline glyphs. The error icon is `Icons.error_outline`, because `Icons.error_outlined` draws a filled disc that looks heavier than the info, warning, and success icons.
- Icons use `Icons.adaptive` for back, share, and more, as the design README says.
- No component uses another `.adaptive` constructor, such as `Switch.adaptive` or `AlertDialog.adaptive`. On iOS those show Cupertino widgets, which do not use the TailTag tokens or the contrast table.

### Component color pairs

The [contrast table](README.md#contrast-table) in the design README covers the token pairs. Some components put a color on a container surface that the table does not list. These tables add those pairs. The ratios use the same WCAG 2.2 formula on the values in `tokens.json` (light) and `tokens.dark.json` (dark).

#### Light theme

| Foreground | Background | Kind | Ratio | Minimum | Result | Where |
|---|---|---|---|---|---|---|
| `primary` | `surfaceContainerLowest` | Text | 6.27:1 | 4.5:1 | Pass | Text button label and selected title in a dialog, sheet, or card |
| `error` | `surfaceContainerLowest` | Text | 5.44:1 | 4.5:1 | Pass | Text field label and error text inside a card, sheet, or dialog |
| `primary` | `surfaceContainer` | Text | 6.27:1 | 4.5:1 | Pass | Selected navigation bar label |
| `outline` | `surfaceContainer` | Component edge | 4.85:1 | 3:1 | Pass | Text field and chip edge |
| `onSurfaceVariant` | `secondaryContainer` | Icon | 5.43:1 | 3:1 | Pass | Row icon and empty state icon |
| `onSurfaceVariant` | `primaryContainer` | Icon | 5.42:1 | 3:1 | Pass | QR button of a suit card |
| `primary` | `primaryContainer` | Text | 5.11:1 | 4.5:1 | Pass | Selected chip and selected navigation destination |
| `outlineVariant` | `surfaceContainerLowest` | Decorative divider | 1.35:1 | None | Decorative only | Divider in a grouped list card |
| `primary` | `surfaceContainerLowest` | Focus indicator | 6.27:1 | 3:1 | Pass | Focus ring in a card, sheet, or dialog |
| `primary` | `surfaceContainer` | Focus indicator | 6.27:1 | 3:1 | Pass | Focus ring of a navigation destination, and the focused text field border |
| `primary` | `primaryContainer` | Focus indicator | 5.11:1 | 3:1 | Pass | Focus ring of a selected choice row |

#### Dark theme

| Foreground | Background | Kind | Ratio | Minimum | Result | Where |
|---|---|---|---|---|---|---|
| `primary` | `surfaceContainerHigh` | Text | 9.77:1 | 4.5:1 | Pass | Text button label and selected title in a card, dialog, or bottom sheet |
| `error` | `surfaceContainerHigh` | Text | 5.72:1 | 4.5:1 | Pass | Text field label and error text inside a card, dialog, or bottom sheet |
| `primary` | `surfaceContainer` | Text | 10.81:1 | 4.5:1 | Pass | Selected navigation bar label |
| `outline` | `surfaceContainer` | Component edge | 5.03:1 | 3:1 | Pass | Text field and chip edge |
| `onSurfaceVariant` | `secondaryContainer` | Icon | 6.56:1 | 3:1 | Pass | Row icon and empty state icon |
| `onSurfaceVariant` | `primaryContainer` | Icon | 5.94:1 | 3:1 | Pass | QR button of a suit card |
| `primary` | `primaryContainer` | Text | 7.34:1 | 4.5:1 | Pass | Selected chip and selected navigation destination |
| `outline` | `surfaceContainerHigh` | Component edge | 4.55:1 | 3:1 | Pass | Component edge inside a card, dialog, or bottom sheet |
| `outlineVariant` | `surfaceContainerHigh` | Decorative divider | 1.34:1 | None | Decorative only | Divider in a grouped list card |
| `primary` | `surfaceContainer` | Focus indicator | 10.81:1 | 3:1 | Pass | Focus ring of a navigation destination, and the focused text field border |
| `primary` | `primaryContainer` | Focus indicator | 7.34:1 | 3:1 | Pass | Focus ring of a selected choice row |
| `primary` | `surfaceContainerHigh` | Focus indicator | 9.77:1 | 3:1 | Pass | Focus ring in a card, dialog, or bottom sheet |

These pairs come from the design README contrast tables and also cover new uses in this file:

- `onPrimaryContainer` on `primaryContainer` (10.03:1 in light, 9.98:1 in dark): the secondary button and the selected choice row.
- `onSecondaryContainer` on `secondaryContainer` (14.73:1 in light, 11.96:1 in dark): the image placeholders.
- `onPrimary` on `primary` (6.27:1 in light, 10.52:1 in dark): the primary button.

The secondary button fill, `primaryContainer`, has a 1.12:1 ratio on `surface` in light and 1.60:1 in dark. The `outline` edge around it has 4.42:1 in light and 5.45:1 in dark, so the shape of the button meets the 3:1 minimum.

If a token value changes, update these tables with the README contrast tables.

### Pull to refresh

- Lists that show server data use pull to refresh: conventions (F3), fursuits (F4), activations (F5), catch history (F9), catch requests (F10), and requests to review (F11).
- The widget is `RefreshIndicator`, not `RefreshIndicator.adaptive`.
- Pull to refresh is never the only way to reload. A screen also reloads when it opens, and an error banner has a "Try again" action. This gives a way to reload without a drag gesture.

## Components

### Button

#### Use

Use a button for an action that the player starts, such as save, enroll, or confirm a catch.

Flows: F1 sign-in, F2 save profile, F3 enroll, F4 save fursuit, F5, F7, and F10 confirm in a dialog, F8 confirm a catch, F11 approve, decline, restore, and remove a block.

#### Do not use

- Do not use a button to go to another screen from a list. Use a [list row](#list-row).
- Do not use a button for an on or off setting. Use a [switch](#switch).
- Do not use a button with only an icon. Use an [icon button](#icon-button).

#### Flutter widget

| Variant | Widget | Theme class |
|---------|--------|-------------|
| Primary | `FilledButton` | `FilledButtonThemeData` |
| Secondary | `FilledButton` with the primary container colors | `FilledButtonThemeData` |
| Text | `TextButton` | `TextButtonThemeData` |
| Destructive | `FilledButton` with the error colors | `FilledButtonThemeData` |

Flutter gives `FilledButton.tonal` the secondary container colors by default. The theme cannot tell one filled button variant from another, so `TailTagButton` sets the secondary and destructive colors on each button. The shape, size, and text style come from the theme.

The TailTag widget `TailTagButton` builds every variant and the loading state. It wraps the Material button. Features use it for every button, so no feature sets the tonal or destructive colors itself. See the loading row in the states table.

#### Content limits

- The label is a verb or a short verb phrase, for example "Save" or "Confirm catch". It has at most three words.
- The label never says "OK" or "Yes". It names the action.
- A button can have one leading icon. The icon comes before the label.
- A screen has at most one primary button.
- At 200% text scale, the label wraps and the button grows taller. The label never clips.

#### Variants

| Variant | Use |
|---------|-----|
| Primary | The main action on a screen or in a sheet. A solid `color.scheme.primary` pill. |
| Secondary | Other actions. A tonal pill in the primary container colors, with a thin edge. |
| Text | A button with no fill. Use it for the secondary action in a dialog or a banner. Outside them, use it for a quiet action next to stronger ones, for example "Change convention" in a card or a link to the privacy policy. In code, it is `TailTagButtonVariant.secondaryText`. |
| Destructive | Only the confirm action in a confirmation dialog. See [Confirmation](#confirmation). |

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | Variant colors | Starts the action on tap |
| Pressed | Pressed state layer | Not applicable |
| Focused | Focus ring. On a secondary button, the ring replaces the edge. | Enter or space starts the action |
| Disabled | Disabled colors, with no edge | No action. Use it only while another action runs, not to show form errors. |
| Loading | The label is hidden but keeps its space. A small spinner shows in the center. | The button is disabled and keeps its size. It shows the spinner after 500 ms. |
| Error | Not applicable | The screen shows the error in a status banner. |

#### Accessibility

- Role: button. The label is the button text.
- Loading: the screen reader still reads the label, with the value "Loading".
- Touch target: at least `size.minTarget` wide and high.
- Focus: focus ring, from the shared state rules.
- 200% text scale: the label wraps and the button grows taller.

#### Tokens

- Primary: `color.scheme.primary`, `color.scheme.onPrimary`
- Secondary: `color.scheme.primaryContainer` for the fill, `color.scheme.onPrimaryContainer` for the label, `color.scheme.outline` for the edge
- Text: `color.scheme.primary` for the label, or the banner text color
- Destructive: `color.scheme.error`, `color.scheme.onError`
- Label: `typography.labelLarge`
- Shape: stadium shape. See [Shape](README.md#shape).
- Height: the visible button is at least `size.minTarget` high.
- Side padding: `spacing.xl`. A text button uses `spacing.lg`.
- Icon: `size.icon.small`. Gap between icon and label: `spacing.xs`.
- Spinner: `size.icon.small`
- Target: `size.minTarget`

### Icon button

#### Use

Use an icon button for a common action when an icon is clear without text, such as share or more.

Flows: F2 and F4 edit the photo, and the top app bar actions in every flow.

#### Do not use

- Do not use an icon button when the icon meaning is not clear. Use a [button](#button) with a label.
- Do not use an icon button for the main action on a screen.

#### Flutter widget

`IconButton` (the standard variant), styled through `IconButtonThemeData`.

#### Content limits

- One Material icon, in the Outlined style.
- The `tooltip` is required. It gives the screen reader label and the long-press hint.
- The tooltip text is a short verb phrase, for example "Edit photo".

#### Variants

Standard only. There are no filled or tonal icon buttons. The round QR button on the suit card is the one exception. See [Feature-owned parts](#feature-owned-parts).

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | `color.scheme.onSurfaceVariant` icon | Starts the action on tap |
| Pressed | Pressed state layer | Not applicable |
| Focused | Focus ring | Enter or space starts the action |
| Disabled | Disabled colors | No action |
| Loading | Not applicable | Not applicable |
| Error | Not applicable | Not applicable |

#### Accessibility

- Role: button. The label comes from `tooltip`.
- Touch target: at least `size.minTarget` wide and high.
- Focus: focus ring.
- 200% text scale: icons do not scale with text. The tooltip text scales.

#### Tokens

- `color.scheme.onSurfaceVariant`
- `size.icon.medium`
- `size.minTarget`

### Text field

#### Use

Use a text field for text that the player types.

Flows: F1 email and sign-in code, F2 display name and handle, F4 fursuit name.

#### Do not use

- Do not use a text field to show a value that the player cannot change. Show it in an info [list row](#list-row).
- Do not use a text field to pick from a fixed list. Use a [bottom sheet](#bottom-sheet) with choice rows.

#### Flutter widget

The TailTag widget `TailTagTextField`. It shows the label above a Material `TextField` and joins a `Form` like a `TextFormField`. The box is filled with `color.scheme.surfaceContainer` and has an `OutlineInputBorder`. The theme styles the box through `InputDecorationThemeData`. Features use the widget for every text field.

#### Content limits

- The label sits above the box and is always visible. It has at most three words. A hint inside the field never replaces the label.
- Helper text is optional. It is one short sentence below the field.
- Error text is one sentence. It says what is wrong and how to fix it, for example "Enter a name".
- Helper and error text wrap to at most three lines.
- A field with a server limit shows a counter and stops input at the limit. See [Names and long text](#names-and-long-text).
- An optional field adds "(optional)" to its label. A required field has no mark.

#### Variants

Outlined only, with a filled box. There are no Material filled text fields, which have only a bottom line. The v1 component sheet shows a box with no edge. The app keeps the thin edge, because a component edge needs 3:1.

Keyboard settings depend on the field:

| Field | Keyboard type | Autofill hint | Other |
|-------|---------------|---------------|-------|
| Email | Email | Email | No autocorrect |
| Sign-in code | Number | One-time code | No autocorrect |
| Display name and fursuit name | Text | None | Capitalize words |
| Handle | Text | Username | No autocorrect, no capitals |

Each field except the last uses the "next" keyboard action. The last field uses "done", and "done" submits the form.

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | `color.scheme.outline` border, label in `color.scheme.onSurfaceVariant` | Accepts input |
| Pressed | Not applicable | A tap focuses the field. |
| Focused | Thicker `color.scheme.primary` border | The keyboard opens. |
| Disabled | Disabled colors | No input. Fields are disabled only while their form saves. |
| Loading | Not applicable | The form shows loading on its submit button. |
| Error | `color.scheme.error` border and label. Error text replaces helper text. The field shows no error icon. | Validation follows [Forms and validation](#forms-and-validation). |

#### Accessibility

- Role: text field. The screen reader reads the label one time with the value. The helper or error text and the counter are separate items.
- Error: the error text below the field is the non-color cue. Color is never the only signal. The field has no error icon, because the theme cannot add one and a per-field icon depends on each feature to remember it.
- Touch target: the field is at least `size.minTarget` high.
- Focus: the focused border meets the 3:1 focus contrast in the design README.
- 200% text scale: the label, value, helper, and error text grow. The field grows taller. Helper and error text wrap.

#### Tokens

- `color.scheme.outline`, `color.scheme.primary`, `color.scheme.error`, `color.scheme.onSurface`, `color.scheme.onSurfaceVariant`
- `color.scheme.surfaceContainer` for the fill
- `typography.labelMedium` for the label, `spacing.xs` between the label and the box
- `typography.bodyLarge` for input, `typography.bodySmall` for helper, error, and counter text
- `radius.medium`
- `spacing.lg` between fields
- `size.minTarget`

### Section header

#### Use

Use a section header above a group of content on a screen, for example "Recent catches" above a row of photos.

Screens: home, convention picker, requests, suit detail, sign-in methods, and account deletion.

Flows: F1, F3, F9 to F11.

#### Do not use

- Do not use a section header for the title of a screen. Use the [top app bar](#top-app-bar).
- Do not use its action for the main action of a screen. Use a primary [button](#button).

#### Flutter widget

The TailTag widget `SectionHeader`. Its action is a text [button](#button). The parent sets the space around it.

#### Content limits

- The title has one to four words. It wraps, and it never ends in an ellipsis.
- An optional count follows the title, for example "Waiting for you · 2".
- One optional text action, for example "See all". The action needs a label for the screen reader that names the section, because several sections can have the same action.

#### Variants

Title only, title with a count, and title with an action.

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | Bold title at the start, action at the end | The action starts on tap. |
| Pressed | Not applicable. The button has its own states. | Not applicable |
| Focused | Not applicable. The button has its own states. | Not applicable |
| Disabled | Not applicable | Not applicable |
| Loading | Not applicable | Not applicable |
| Error | Not applicable | Not applicable |

#### Accessibility

- The title is a header for the screen reader. It reads the count as part of the title, for example "Waiting for you, 2".
- Touch target: the action follows the [button](#button) rules.
- Focus: only the action takes focus.
- 200% text scale: the title wraps next to the action.

#### Tokens

- `color.scheme.onSurface` for the title, `color.scheme.primary` for the action
- `typography.titleMedium` for the title, `typography.labelLarge` for the action

### Card

#### Use

Use a card to group content about one thing, such as one fursuit or one convention, on a screen with other content.

Flows: F3 the active convention summary, F4 the fursuit detail header, F7 the frame around the QR code, F8 the fursuit preview before a catch, F11 the count of requests to review on the convention home.

#### Do not use

- Do not use a card for the items of a long list. Use a [list row](#list-row), or a [photo tile](#photo-tile) in a grid.
- Do not put a card inside another card.
- Do not use a card only as decoration.

#### Flutter widget

`Card` (the elevated default), styled through `CardThemeData`. A card that opens something wraps its content in an `InkWell`, so the whole card is one target.

#### Content limits

- One title. A name in the title follows the two-line rule in [Names and long text](#names-and-long-text).
- At most three lines of supporting text, then an ellipsis.
- An optional [avatar](#avatar) or fursuit photo. A photo at the top of a card sits `spacing.sm` from the card edges, like the art on a trading card. Its `radius.small` corners plus the `spacing.sm` gap match the `radius.large` card corners.
- A card is either one tap target, or it has its own buttons. It is never both.
- At most two buttons in a card.

#### Variants

Elevated only.

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | `color.scheme.surfaceContainerLowest` (light) or `color.scheme.surfaceContainerHigh` (dark) fill with a `color.scheme.shadow` shadow, at `elevation.level1` | A tappable card opens its target. |
| Pressed | Pressed state layer over the card (tappable cards only) | Not applicable |
| Focused | [Focus ring](#focus-ring) outside the edge (tappable cards only) | Enter or space opens the target. |
| Disabled | Not applicable | Not applicable |
| Loading | Not applicable | The screen shows the loading indicator. |
| Error | Not applicable | The screen shows a status banner. |

#### Accessibility

- A tappable card is one semantics node with the button role. Its label joins the title and the key text.
- A card with buttons is a group. Each button is its own target.
- Touch target: a tappable card is at least `size.minTarget` high.
- 200% text scale: the card grows taller. Text never clips.
- Focus: a tappable card shows the focus ring. A card with buttons takes no focus of its own. Its buttons do.

#### Tokens

- `color.scheme.surfaceContainerLowest` (light) or `color.scheme.surfaceContainerHigh` (dark), `color.scheme.onSurface`, `color.scheme.onSurfaceVariant`
- `color.scheme.shadow` for the shadow
- `elevation.level1`
- `radius.large`
- `spacing.lg` for padding, `spacing.md` between parts, `spacing.sm` around a top photo
- `typography.titleLarge` for the title, `typography.bodyMedium` for supporting text

### List row

#### Use

Use a list row for one item in a list, or for one setting or value.

Flows: F2 profile values, F3 conventions, F4 fursuits, F5 activations, F9 catch history, F10 catch requests, F11 requests to review.

#### Do not use

- Do not use a list row for an on or off setting. Use a [switch](#switch), which is a switch list row.
- Do not use a list row for a single item that needs a photo and several actions. Use a [card](#card).

#### Flutter widget

`ListTile`, styled through `ListTileThemeData`.

#### Content limits

- Leading: an optional [avatar](#avatar), one icon, or one icon in a circle (`RowIcon`). The circle has the size of a small avatar. In one list, all rows use the same kind.
- Title: one name or label. A name follows the two-line rule in [Names and long text](#names-and-long-text).
- Subtitle: optional. It wraps to two lines and then ends with an ellipsis.
- Trailing: optional. One [badge](#badge), or one icon.
- No dividers between rows, except in a [grouped list card](#grouped-list-card).

#### Variants

| Variant | Use | Trailing |
|---------|-----|----------|
| Navigation row | Opens a detail screen, for example a fursuit | Optional badge |
| Info row | Shows a value that the player cannot change here, for example the handle | None |
| Choice row | One choice in a bottom sheet, for example a convention | `Icons.check` when selected |

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | Transparent background on the screen surface | A navigation or choice row acts on tap. |
| Pressed | Pressed state layer with `radius.large` corners | Not applicable |
| Focused | [Focus ring](#focus-ring) inside the edge | Enter or space acts. |
| Disabled | Disabled colors | No action. Use it only when the reason shows on the screen. |
| Loading | Not applicable | The list shows the loading indicator. |
| Error | Not applicable | The list shows a status banner. |
| Selected (choice row) | `color.scheme.primaryContainer` fill with `radius.large` corners. Title and `Icons.check` in `color.scheme.onPrimaryContainer`. | The screen reader reads "selected". |

#### Accessibility

- Each row is one semantics node. Its label joins the title, subtitle, and badge text.
- A navigation row and a choice row have the button role. An info row has no role.
- A choice row reports its selected state.
- Touch target: at least `size.minTarget` high.
- Focus: focus ring.
- `RowIcon` is excluded from semantics, because the title says the same thing.
- 200% text scale: the row grows taller. The leading avatar stays at the top.

#### Tokens

- `color.scheme.onSurface` for the title, `color.scheme.onSurfaceVariant` for the subtitle and icons
- `color.scheme.primaryContainer` for the selected fill, `color.scheme.onPrimaryContainer` for the selected title and check
- `color.scheme.secondaryContainer` for the circle of a round icon, `color.scheme.onSurfaceVariant` for its icon, `size.avatar.small` for its size
- `typography.bodyLarge` for the title, `typography.bodyMedium` for the subtitle
- `radius.large` for the pressed, focused, and selected shape
- `spacing.lg` side padding, `spacing.md` between parts
- `size.icon.medium`, `size.minTarget`

### Grouped list card

#### Use

Use a grouped list card for a short group of [list rows](#list-row) or [switches](#switch) that belong together, for example the settings of one suit.

Screens: suit detail and passkeys.

Flows: F1, F5, F6, F11.

#### Do not use

- Do not use it for a list that can be long or loads more pages, because it builds every row at once. Use list rows with no card.
- Do not put a card inside it.

#### Flutter widget

The TailTag widget `GroupedListCard`. It is a [card](#card) with a column of rows. Each row that a player can press sits in a `FocusRing`.

#### Content limits

- An optional title inside the card, in the style of a [section header](#section-header).
- Rows follow the [list row](#list-row) rules.
- A divider sits between two rows. It does not sit above the first row or below the last row.

#### Variants

With a title and without a title.

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | The card look, with dividers that start and end `spacing.lg` from the edges | The rows have the actions. |
| Pressed | Not applicable. The rows have their own states. | Not applicable |
| Focused | Not applicable. The rows have their own states. | Not applicable |
| Disabled | Not applicable | Not applicable |
| Loading | Not applicable | Not applicable |
| Error | Not applicable | Not applicable |

#### Accessibility

- The card has no role. Each row is its own semantics node.
- The title is a header for the screen reader.
- Touch target and focus: each row follows its own rules. The ring of a row sits inside the edge, so the card does not cut it off.
- 200% text scale: the rows and the card grow taller.

#### Tokens

- The [card](#card) tokens for the fill, corners, and shadow
- `color.scheme.outlineVariant` for the dividers, which are decorative
- `typography.titleMedium` for the title
- `spacing.lg` around the title and beside the dividers, `spacing.xs` below the title

### Photo tile

#### Use

Use a photo tile for a fursuit in a grid or in a row of photos.

Screens: home and the catch list.

Flows: F4, F9.

#### Do not use

- Do not use a photo tile for a player. Use a [list row](#list-row) with an [avatar](#avatar).
- Do not use it for the one fursuit that a screen is about. Use a large avatar or a card with a photo.

#### Flutter widget

The TailTag widget `PhotoTile`. It is a [card](#card) with an [avatar](#avatar) of the tile size, so it uses the same image cache and the same placeholder. The parent sets its width and must not fix its height, because the tile grows with its text.

#### Content limits

- A square photo that reaches the edges of the tile.
- The name wraps to two lines and then ends with an ellipsis.
- One detail, for example the catch time. It wraps and is never cut off.
- One optional menu button at the lower end corner, for example to report the fursuit.

#### Variants

| Variant | Use |
|---------|-----|
| Fursuit | A fursuit that the player can open |
| Not available | A fursuit that is no longer available. The name says so. The tile shows the paw icon and no photo, and it has no menu. |

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | The photo. With no photo, the initials. | A tap opens the fursuit. |
| Pressed | Pressed state layer over the part with no photo | Not applicable |
| Focused | [Focus ring](#focus-ring) outside the edge | Enter or space opens the fursuit. |
| Disabled | Not applicable | Not applicable |
| Loading | The initials show until the photo loads. | No spinner shows. |
| Error | The initials show if the photo fails and has no cached copy. | No error text shows. |

#### Accessibility

- The tile is one semantics node with the button role. Its label joins the name and the detail. The photo is excluded from semantics.
- A tile that is not available has no role and no action.
- The menu button is a separate control. It shows only its own focus ring.
- Touch target: the tile and the menu button are each at least `size.minTarget` wide and high.
- 200% text scale: the tile grows taller. Above a text scale of 1.3, a screen shows fewer tiles in one row, so no word breaks in the middle.

#### Tokens

- The [card](#card) tokens for the fill, corners, and shadow
- `color.scheme.secondaryContainer` and `color.scheme.onSecondaryContainer` for the placeholder
- `color.scheme.onSurface` for the name, `color.scheme.onSurfaceVariant` for the detail
- `typography.titleMedium` for the name, `typography.bodySmall` for the detail, `typography.headlineMedium` for the initials
- `spacing.sm` above the name, `spacing.md` at the sides and below, `spacing.xs` between the name and the detail
- `size.minTarget` for the space beside the menu button

### Stat

#### Use

Use a stat for a number, or another short value, with its label. For example, "2" with "Catches".

Screens: home, suit list, and suit detail.

Flows: F4.

#### Do not use

- Do not use a stat for the state of an item. Use a [badge](#badge).
- Do not use a stat for a number that waits for the player. Use a [count badge](#count-badge). The one exception is "To review" on home, because the review card below it has the action.

#### Flutter widget

The TailTag widget `Stat`. `StatRow` puts two or three stats side by side with equal widths.

#### Content limits

- The label has one or two words, for example "Last out".
- The value is a number or a short date. It wraps, and it never ends in an ellipsis.
- Zero shows as "0".
- A value that the app does not have shows a dash. The feature must give a screen reader text that says why, for example "Loading", "Not available", or "Never".

#### Variants

| Variant | Use |
|---------|-----|
| Boxed | The value above the label, both in the center of a [card](#card) of their own. They stay in the center when the boxes stack. Use it on the screen surface. |
| Plain | The label above the value, both at the start, with no box. Use it inside a card. |

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | The value and the label | No action |
| Pressed | Not applicable | Not applicable |
| Focused | Not applicable | Not applicable |
| Disabled | Not applicable | Not applicable |
| Loading | A dash in place of the value | The screen reader reads that the value loads. No spinner shows. |
| Error | A dash in place of the value | The screen reader reads that the value is not available. No banner shows. |

#### Accessibility

- The screen reader reads the label first and then the value, for example "Catches, 2". For a missing value, it reads the reason, for example "Catches, loading".
- A boxed stat is one semantics node. A plain stat joins the node of the card around it.
- Touch target and focus: not applicable. A stat has no action.
- 200% text scale: the stats of a `StatRow` stack above a text scale of 1.3. They also stack when a label does not fit on one line. No word breaks in the middle.

#### Tokens

- The [card](#card) tokens for the box
- `color.scheme.onSurface` for the value, `color.scheme.onSurfaceVariant` for the label
- `typography.titleLarge` for a boxed value, `typography.titleMedium` for a plain value, `typography.labelMedium` for the label
- `spacing.md` for the padding of the box, `spacing.xs` between the value and the label, `spacing.sm` between two stats

### Avatar

#### Use

Use an avatar for the image of a player or a fursuit. It also shows the [image placeholder](README.md#image-placeholders) when there is no image.

Flows: F2 the player avatar, F4 the fursuit photo, F8 the catch preview, F9 the fursuits in catch history, F10 the fursuits in catch requests, F11 the fursuits in requests to review.

#### Do not use

- Do not use an avatar for an icon. Use the icon on its own.
- Do not use an avatar without the name next to it.

#### Flutter widget

A TailTag widget. It clips the image to a circle with `ClipOval` for the circle variants, and with `ClipRRect` for the photo variant. It loads the image through the app image cache with `CachedNetworkImageProvider`. A known image shows at once, also with a new presigned URL and after an app restart. The placeholder shows while an image loads and when an image with no cached copy fails. The image replaces the placeholder with no fade. [Image cache](../development/mobile.md#image-cache) explains the cache.

The widget takes an image URL, a name, and a kind: player or fursuit.

#### Content limits

- The image fills the shape (`BoxFit.cover`). The mobile app crops each new photo to a 1:1 square before upload, and the server stores the uploaded image without server-side cropping. Circular and rounded-square edges remain visual clips.
- The placeholder shows up to two initials. The initials are the first character of the first two words of the name.
- If the name is empty, the placeholder shows `Icons.person_outlined` for a player or `Icons.pets_outlined` for a fursuit.
- Player and fursuit placeholders have the same gray colors. The name and the empty-name icon tell the kinds apart.

#### Variants

| Variant | Shape | Use |
|---------|-------|-----|
| Small | Circle, `size.avatar.small` | List rows |
| Large | Circle, `size.avatar.large` | The profile header and the fursuit detail header |
| Photo | Square with `radius.small` corners, the full width of its card less `spacing.sm` on each side | The catch preview (F8) |
| Tile | Square with no corners of its own, the full width of the tile | Only inside a [photo tile](#photo-tile) |

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | The image | Not applicable |
| Pressed | Not applicable | An avatar has no action. A list row or card around it has the action. |
| Focused | Not applicable | Not applicable |
| Disabled | Not applicable | Not applicable |
| Loading | The placeholder shows until the image loads. | No spinner shows. |
| Error | The placeholder shows if the image fails to load and has no cached copy. A cached copy shows when its presigned URL has expired. | No error text shows. |

#### Accessibility

- The avatar is excluded from semantics, because the name always shows next to it.
- The initials do not scale with text. They scale with the avatar size, so they never overflow the circle.
- The placeholder colors meet the contrast table in the design README.
- Touch target: not applicable. An avatar has no action.
- Focus: not applicable. Focus goes to the row or card around the avatar.
- 200% text scale: the avatar keeps its size. The name next to it grows.

#### Tokens

- Placeholder: `color.scheme.secondaryContainer` background, `color.scheme.onSecondaryContainer` initials and icon
- `typography.titleMedium` for small initials, `typography.headlineMedium` for the other sizes
- `radius.small` for the photo variant
- `size.icon.medium` for the placeholder icon
- `size.avatar.small` and `size.avatar.large` for the circle variants

### Badge

#### Use

Use a badge for a short label that shows the state of an item. A badge has no action.

Flows: F3 the active convention, F5 the activation state of a fursuit, F6 a fursuit that is out, F10 the state of a catch request, F11 the state of a request to review and a blocked player.

#### Do not use

- Do not use a badge for an action or a filter. Use a [chip](#chip).
- Do not use a badge for a count.
- Do not use a badge for a long message. Use a [status banner](#status-banner).

#### Flutter widget

A TailTag widget, `StatusBadge`. It builds a `Chip` with no action and no border. The chip theme styles filter chips as pills, so the badge sets its own shape and its variant colors from the `ThemeExtension`.

#### Content limits

- The label has one to three words, for example "Active" or "No longer available". Features write the label.
- The label is one line. Above a text scale of 1.3, a label that does not fit wraps to a second line. The badge never uses an ellipsis, so the label must be short.
- Success, warning, and error badges have the status icon of their variant. A neutral badge has no icon. A feature can choose one Outlined icon for any variant, for example a clock for a request that waits.
- A badge is a label, not a control, so it is a rounded rectangle and not a pill. This keeps it apart from a [chip](#chip).

#### Variants

Variants use status meanings only. Features map their states onto these variants. No variant names a business state.

| Variant | Background | Text and icon | Icon |
|---------|------------|---------------|------|
| Neutral | `color.scheme.surfaceContainerHighest` | `color.scheme.onSurfaceVariant` | Optional |
| Success | `color.status.successContainer` | `color.status.onSuccessContainer` | `Icons.check_circle_outlined` |
| Warning | `color.status.warningContainer` | `color.status.onWarningContainer` | `Icons.warning_amber_outlined` |
| Error | `color.status.errorContainer` | `color.status.onErrorContainer` | `Icons.error_outline` |

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | Variant colors | No action |
| Pressed | Not applicable | Not applicable |
| Focused | Not applicable | Not applicable |
| Disabled | Not applicable | Not applicable |
| Loading | Not applicable | Not applicable |
| Error | Not applicable. The error variant is a meaning, not a state. | Not applicable |

#### Accessibility

- The badge text is part of the label of the row or card around it. The badge has no role of its own.
- The icon and the text are the non-color cue.
- 200% text scale: the badge grows. If it does not fit next to the title, it moves below the title. In a list row, `StatusBadge.rowTrailing` and `StatusBadge.rowSubtitle` move it below the title when the text scale is above 1.3.
- Touch target: not applicable. A badge has no action.
- Focus: not applicable. Focus goes to the row or card around the badge.

#### Tokens

- The variant colors in the table above
- `typography.labelLarge`
- `radius.small`
- `spacing.xs` between the icon and the label, and at each side
- `size.icon.small`

### Chip

#### Use

Use a filter chip to narrow a list.

Flows: F9 filter catch history by convention.

#### Do not use

- Do not use a chip to show a state. Use a [badge](#badge).
- Do not use a chip for a main action. Use a [button](#button).

#### Flutter widget

`FilterChip`, styled through `ChipThemeData`.

#### Content limits

- The label has one to three words. A convention name in a chip wraps to two lines and then ends with an ellipsis.
- Chips sit in one row that scrolls sideways. Above a text scale of 1.3, they sit in a `Wrap` and move to a new line when they do not fit.
- A group of filter chips allows one choice unless the feature needs more. An "All" chip clears the filter.

#### Variants

Filter only. There are no assist, input, or suggestion chips. The v1 component sheet draws a filter chip like a badge. The app keeps the pill and its edge, because a badge has no action.

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | `color.scheme.surfaceContainer` fill, `color.scheme.outline` border, label in `color.scheme.onSurfaceVariant` | Selects on tap |
| Pressed | Pressed state layer | Not applicable |
| Focused | Focus ring | Enter or space selects. |
| Disabled | Disabled colors | No action. Use it only while the list reloads. |
| Loading | Not applicable | The list shows the loading indicator. |
| Error | Not applicable | The list shows a status banner. |
| Selected | `color.scheme.primaryContainer` fill, `color.scheme.outline` border, label and check mark in `color.scheme.primary` | The screen reader reads "selected". |

#### Accessibility

- Role: button, with a selected state.
- The check mark is the non-color cue for selection.
- Touch target: at least `size.minTarget` high, with Material tap target padding.
- Focus: focus ring.
- 200% text scale: chips grow, and the row wraps to new lines.

#### Tokens

- `color.scheme.surfaceContainer`, `color.scheme.outline`, `color.scheme.onSurfaceVariant`
- `color.scheme.primaryContainer`, `color.scheme.primary` for the selected chip
- `typography.labelLarge`
- Shape: stadium shape, because a chip is pressable
- `spacing.sm` side padding and `spacing.xs` top and bottom padding, `spacing.sm` between chips
- `size.icon.small`, `size.minTarget`

### Dialog

#### Use

Use a dialog for a decision that the player must make before the app continues. Today this is only the confirmation before an action that cannot be undone. See [Confirmation](#confirmation).

Flows: F5 deactivation, F7 tag replacement, F10 withdrawal.

#### Do not use

- Do not use a dialog for a choice from a list or for a form. Use a [bottom sheet](#bottom-sheet).
- Do not use a dialog to report success. Use a [snackbar](#snackbar).
- Do not use a dialog for an error. Use a [status banner](#status-banner).

#### Flutter widget

`AlertDialog` shown with `showDialog`, styled through `DialogThemeData`. Not `AlertDialog.adaptive`.

#### Content limits

- Title: one question that names the action, for example "Replace this tag?". It has the regular weight, and the dialog has no icon.
- Body: at most two sentences. They say what happens, for example "Players can no longer catch with the old code."
- Actions: two buttons. The secondary button "Cancel" comes first. The confirm button comes second and uses a verb, for example "Replace tag".

#### Variants

Confirmation only.

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | `color.scheme.surfaceContainerLowest` (light) or `color.scheme.surfaceContainerHigh` (dark) fill over a scrim | Cancel, back, and a tap on the scrim close the dialog with no action. |
| Pressed | Not applicable. The buttons have their own states. | Not applicable |
| Focused | Not applicable. The buttons have their own states. | Focus stays inside the dialog. |
| Disabled | Not applicable | Not applicable |
| Loading | The confirm button shows its loading state. | The dialog stays open until the server answers. Cancel is disabled. |
| Error | Not applicable | The dialog closes, and the screen shows a status banner. |

After success, the dialog closes and a snackbar confirms the action.

#### Accessibility

- Role: dialog. The screen reader starts on the title.
- Focus stays inside the dialog until it closes.
- 200% text scale: the body scrolls. The buttons stack in a column when they do not fit in a row.
- Touch target: each button is at least `size.minTarget` high.

#### Tokens

- `color.scheme.surfaceContainerLowest` (light) or `color.scheme.surfaceContainerHigh` (dark), `color.scheme.onSurface`, `color.scheme.onSurfaceVariant`, `color.scheme.scrim`
- `elevation.level3`
- `radius.extraLarge`
- `typography.headlineSmall` in weight 400 for the title, `typography.bodyMedium` for the body
- `spacing.xl` for padding

### Bottom sheet

#### Use

Use a bottom sheet for a choice from a short list or for a short form.

Flows: F2 and F4 the photo choices (take photo, choose photo, remove photo), F3 pick the active convention.

#### Do not use

- Do not use a bottom sheet for a decision about an action that cannot be undone. Use a [dialog](#dialog).
- Do not open a bottom sheet from another bottom sheet.
- Do not use a bottom sheet for a long form. Use a full screen.

#### Flutter widget

`showModalBottomSheet` with `showDragHandle: true` and `useSafeArea: true`, styled through `BottomSheetThemeData`. A sheet with a text field also uses `isScrollControlled: true`, so the keyboard does not cover the field. The account sheet uses it too, so the sheet is as high as its items.

#### Content limits

- An optional title.
- A choice sheet has choice [list rows](#list-row). It scrolls when the list is long.
- Rows sit `spacing.sm` in from the sheet edges, so the rounded selected fill does not touch them. The title lines up with the row text, at `spacing.xl` from the sheet edge.
- A form sheet has at most three text fields and one primary button.

#### Variants

| Variant | Contents | Closes when |
|---------|----------|-------------|
| Choice | Choice list rows | The player picks a row |
| Form | Text fields and a primary button | The form saves |

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | `color.scheme.surfaceContainerLowest` (light) or `color.scheme.surfaceContainerHigh` (dark) fill over a scrim | A drag down, back, a tap on the scrim, or the drag handle closes the sheet. |
| Pressed | Not applicable. The rows and buttons have their own states. | Not applicable |
| Focused | Not applicable. The rows and buttons have their own states. | Focus stays inside the sheet. |
| Disabled | Not applicable | Not applicable |
| Loading | A choice sheet shows the loading indicator while its list loads. | The loading rule applies. |
| Error | A status banner shows at the top of the sheet. | The sheet stays open. |

#### Accessibility

- The drag handle has the screen reader label "Dismiss". It closes the sheet without a drag gesture.
- Focus stays inside the sheet until it closes.
- 200% text scale: the sheet content scrolls.
- Touch target: the drag handle, each row, and each button are at least `size.minTarget` high.

#### Tokens

- `color.scheme.surfaceContainerLowest` (light) or `color.scheme.surfaceContainerHigh` (dark), `color.scheme.onSurfaceVariant` for the drag handle, `color.scheme.scrim`
- `elevation.level1`
- `radius.extraLarge` for the top corners
- `typography.titleLarge` for the title
- `spacing.lg` for padding, `spacing.sm` beside the rows of a choice sheet, `spacing.xl` beside its title

### Snackbar

#### Use

Use a snackbar for a short message after an action succeeds.

Flows: F2 "Profile saved", F4 "Suit saved", F6 "Catch session ended. Requests already sent stay for you to review.", F7 "Tag replaced. Print the new one.", F10 "Catch withdrawn.", F11 "Catch approved." and "Catch declined." with "Undo".

#### Do not use

- Do not use a snackbar for an error. Use a [status banner](#status-banner), which stays until the problem is fixed.
- Do not use a snackbar for anything that the player must act on.

#### Flutter widget

`SnackBar` shown through `ScaffoldMessenger`, with `SnackBarBehavior.floating`. The theme class is `SnackBarThemeData`.

#### Content limits

- One short sentence, for example "Catch confirmed".
- No action, with one exception: the F11 "Catch declined." snackbar has an "Undo" action. It sets `persist: false`, because Flutter keeps a snackbar with an action open by default. It closes 10 seconds after the app sent the decline. Restore on the request row has no 10-second limit. It works until the review deadline.
- No icon.
- One snackbar at a time. A new one replaces the old one.

#### Variants

One. A snackbar uses no status color, so its text carries the whole meaning.

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | `color.scheme.inverseSurface` fill | It closes after the Flutter default time. |
| Pressed | Not applicable | Not applicable |
| Focused | Not applicable | Not applicable |
| Disabled | Not applicable | Not applicable |
| Loading | Not applicable | Not applicable |
| Error | Not applicable | Errors use a status banner. |

#### Accessibility

- Flutter announces the snackbar text to the screen reader.
- 200% text scale: the text wraps and the snackbar grows taller.
- Touch target: the F11 "Undo" action is at least `size.minTarget` high. Other snackbars have no action.
- Focus: not applicable. The snackbar does not take focus.

#### Tokens

- `color.scheme.inverseSurface`, `color.scheme.onInverseSurface`
- `typography.bodyMedium`
- `radius.medium`
- `spacing.lg` from the screen edges

### Switch

#### Use

Use a switch for an on or off setting that changes at once on the server.

Flows: F5 a fursuit is active at a convention, F6 a fursuit is out for catching, F11 a fursuit approves catches automatically.

#### Do not use

- Do not use a switch for an action that runs once. Use a [button](#button).
- Do not use a switch inside a form that saves with a button.

#### Flutter widget

`SwitchListTile`, styled through `SwitchThemeData` and `ListTileThemeData`. Not `Switch.adaptive`.

#### Content limits

- The title says what is true when the switch is on, for example "Out for catching".
- The optional subtitle says what the setting does. It wraps to two lines.
- An optional round icon (`RowIcon`) at the start. Above a text scale of 1.3, the row shows no icon, so no word breaks in the middle.

#### Variants

One. The whole row is the target.

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | Off: `color.scheme.outline` track border, which the v1 component sheet does not show, `Icons.close` in the thumb. On: `color.scheme.primary` track, `Icons.check` in the thumb. | A tap sends the change to the server. |
| Pressed | Pressed state layer on the row | Not applicable |
| Focused | [Focus ring](#focus-ring) inside the edge of the row | Enter or space toggles. |
| Disabled | Disabled colors | No action |
| Loading | The row is disabled. After 500 ms, the subtitle says "Updating" and a small spinner shows. | The switch stays in its old position until the server answers. Then it moves. |
| Error | The switch stays in its old position. | The screen shows a status banner. |

The switch waits for the server, because a wrong "out" state misleads other players at the convention.

Turning activation off (F5) shows the confirmation dialog first. See [Confirmation](#confirmation).

#### Accessibility

- Role: switch. The screen reader reads the title and "on" or "off".
- The thumb icon and the thumb position are the non-color cue for on and off.
- Loading: the "Updating" subtitle is the non-motion cue.
- Touch target: the whole row, at least `size.minTarget` high.
- Focus: focus ring.
- 200% text scale: the row grows taller. The switch stays at the end of the row.

#### Tokens

- `color.scheme.primary`, `color.scheme.onPrimary`, `color.scheme.outline`, `color.scheme.surfaceContainerHighest`
- `typography.bodyLarge` for the title, `typography.bodyMedium` for the subtitle, from the list row theme
- `size.icon.small` for the spinner
- `size.minTarget`

### Loading indicator

#### Use

Use a loading indicator while the app waits for the server. See [Loading](#loading).

Flows: every flow.

#### Do not use

- Do not show a loading indicator for a wait shorter than 500 ms.
- Do not use a skeleton.
- Do not use a loading indicator inside a button. The button has its own loading state.

#### Flutter widget

- `CircularProgressIndicator`, indeterminate, styled through `ProgressIndicatorThemeData`. Not `CircularProgressIndicator.adaptive`.
- `RefreshIndicator` for pull to refresh. See [Pull to refresh](#pull-to-refresh).

#### Content limits

- One indicator per loading area.
- Every indicator has a `semanticsLabel`, for example "Loading fursuits".

#### Variants

| Variant | Size | Use |
|---------|------|-----|
| Screen | The Material default size | A screen or list with no content yet. It shows in the center. |
| Small | `size.icon.small` | Inside a button or a switch row |
| Refresh | The Material default size | Pull to refresh on a list that already shows content |

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | `color.scheme.primary` spinner with round ends | Shows after 500 ms |
| Pressed | Not applicable | Not applicable |
| Focused | Not applicable | Not applicable |
| Disabled | Not applicable | Not applicable |
| Loading | This component is the loading state. | Not applicable |
| Error | Not applicable | When the wait ends in an error, the indicator closes and a status banner shows. |

#### Accessibility

- The screen reader reads the `semanticsLabel`.
- The label is the non-motion cue. It covers players who turn off animation.
- Touch target: not applicable. A loading indicator has no action.
- Focus: not applicable. A loading indicator does not take focus.
- 200% text scale: not applicable. The indicator has no text, and its size does not change.

#### Tokens

- `color.scheme.primary`
- `size.icon.small`

### Empty state

#### Use

Use an empty state when a list loads with no items. The home also uses it when the player has no selected convention.

Flows: F3 no conventions are open or none is selected, F4 the player has no fursuits, F5 no fursuit is active at the convention, F9 the player has no catches, F11 no requests to review.

#### Do not use

- Do not use an empty state when the list failed to load. Use a [status banner](#status-banner).
- Do not use an empty state while the list loads. Use a [loading indicator](#loading-indicator).

#### Flutter widget

A TailTag widget. It takes an icon, a title, a body, and an optional action.

The widget is a filled card that fills the width of its parent. It does not sit in another [card](#card). The icon sits in a circle.

#### Content limits

- One Outlined icon.
- A title that says what is empty, for example "No fursuits yet".
- One line of body text that says how to fill the list, for example "Add a fursuit to start playing."
- One optional action: a primary or secondary [button](#button).
- Features write the text.

#### Variants

One.

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | The icon in a circle, the title, the body, and the action in a centered column inside a card | The action starts on tap. |
| Pressed | Not applicable. The button has its own states. | Not applicable |
| Focused | Not applicable. The button has its own states. | Not applicable |
| Disabled | Not applicable | Not applicable |
| Loading | Not applicable | Not applicable |
| Error | Not applicable | Not applicable |

#### Accessibility

- The icon is excluded from semantics.
- The title is a header for the screen reader.
- 200% text scale: the text wraps, and the column scrolls if it does not fit.
- Touch target: the action follows the [button](#button) rules. The rest has no action.
- Focus: only the action takes focus.

#### Tokens

- The [card](#card) tokens for the fill, corners, and shadow
- `color.scheme.secondaryContainer` for the circle, `color.scheme.onSurfaceVariant` for the icon and the body, `color.scheme.onSurface` for the title
- `typography.titleMedium` for the title, `typography.bodyMedium` for the body
- `spacing.xl` for padding
- `spacing.md` below the circle, `spacing.xs` below the title, `spacing.lg` above the action
- `spacing.lg` from the screen edges
- `size.icon.large` for the circle, `size.icon.medium` for the icon

### Status banner

#### Use

Use a status banner for a message that must stay on screen until the problem is fixed or the player acts.

Flows: every flow, for the [generic error text](#generic-error-text). F8 also uses it for a refusal or a wait after a scan. F10 uses it when a withdrawal does not land. F11 uses it when a review action does not land.

#### Do not use

- Do not use a status banner for success. Use a [snackbar](#snackbar).
- Do not use a status banner for an error on one field. Show the error on the [text field](#text-field).

#### Flutter widget

A TailTag widget. It is a rounded block at the top of the content area, below the top app bar. It sits `spacing.lg` from the screen edges, like a card. It is not the Material `MaterialBanner`.

#### Content limits

- One status icon.
- One or two sentences. The text says what happened and what to do next.
- One optional action: a secondary [button](#button) without an outline, for example "Try again". Its label uses the text color of the banner variant.
- An error banner adds a second line, "Report code: XXXX-XXXX", when diagnostics are on. The player can select the code and quote it in a report ([#581](https://github.com/TailTag-Game/tailtag/issues/581)). Other tones never show it.
- The icon is centered on the first line of the text, at any text scale.
- The action sits below the text. Its label starts at the same edge as the text.
- One banner at a time. A new banner replaces the old one.
- The banner has no close button. It goes away when the problem is fixed or the player acts.
- If a new banner shows while the player has scrolled down a list, the list scrolls to its top so the banner is in view ([#542](https://github.com/TailTag-Game/tailtag/issues/542)). A banner is new when it replaces no banner or when its tone or message changes. The scroll uses the Material default motion. If the system asks for reduced motion, the list jumps to its top. In Flutter, wrap the list in `BannerScrollTop` and set `primary: true` on the list.

#### Variants

| Variant | Background | Text and icon | Icon | Example |
|---------|------------|---------------|------|---------|
| Error | `color.status.errorContainer` | `color.status.onErrorContainer` | `Icons.error_outline` | The generic error text |
| Warning | `color.status.warningContainer` | `color.status.onWarningContainer` | `Icons.warning_amber_outlined` | "This TailTag can't be caught right now." (F8) |
| Neutral | `color.scheme.surfaceContainerHighest` | `color.scheme.onSurfaceVariant` | `Icons.info_outlined` | "You already caught this fursuit." (F8) |

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | Variant colors | Stays until the problem is fixed or the player acts |
| Pressed | Not applicable. The action button has its own states. | Not applicable |
| Focused | Not applicable. The action button has its own states. | Not applicable |
| Disabled | Not applicable | Not applicable |
| Loading | The action button shows its loading state after "Try again". | The banner stays until the retry ends. |
| Error | Not applicable. The error variant is a meaning, not a state. | Not applicable |

#### Accessibility

- The banner is a live region, so the screen reader reads it when it shows.
- The icon is excluded from semantics, because the text says the same thing.
- The icon and the text are the non-color cue.
- 200% text scale: the text wraps and the banner grows taller.
- Touch target: the action is at least `size.minTarget` high.
- Focus: only the action takes focus. The live region does not move focus, and the scroll to a new banner does not move focus.

#### Tokens

- The variant colors in the table above
- `typography.bodyMedium`
- `radius.large`
- `spacing.lg` for padding. When the banner has an action, the bottom padding is `spacing.sm`, because the action button has its own padding.
- `spacing.md` between the icon and the text, `spacing.lg` from the screen edges
- `size.icon.medium`

### Top app bar

#### Use

Use a top app bar at the top of each screen. It shows the screen title, the back button, and up to two actions.

Flows: every flow.

#### Do not use

- Do not use a medium or large app bar that collapses on scroll. The app uses the small app bar only.
- Do not put a search field in the app bar.

#### Flutter widget

`AppBar`, styled through `AppBarThemeData`. Flutter adds the back button when the screen can go back. The back button uses `Icons.adaptive.arrow_back`. The Flutter default iOS back icon is a different shape, so #139 sets the back icon through `ActionIconThemeData`.

#### Content limits

- Title: one line, then an ellipsis. The full name shows in the screen body.
- The email and code screens of sign-in have no title in the bar. The screen body has the title as a heading.
- The title starts at the leading edge on Android and iOS. Flutter centers it on iOS by default, so the theme sets `centerTitle` to false. This keeps the Material look on both platforms.
- Actions: at most two [icon buttons](#icon-button).
- More actions go in an overflow menu, a `PopupMenuButton` with `Icons.adaptive.more`.

#### Variants

Small only.

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | `color.scheme.surface` fill, `elevation.level0` | Not applicable |
| Pressed | Not applicable. The buttons have their own states. | Not applicable |
| Focused | Not applicable. The buttons have their own states. | Not applicable |
| Disabled | Not applicable | Not applicable |
| Loading | Not applicable | Not applicable |
| Error | Not applicable | Not applicable |
| Scrolled under | `color.scheme.surfaceContainer` fill, `elevation.level2` | Shows when content scrolls under the bar |

#### Accessibility

- The title is a header for the screen reader.
- The back button has the label "Back".
- 200% text scale: the title stays on one line with an ellipsis. #139 tests that the title does not clip.
- Touch target: the back button, each action, and the overflow menu are at least `size.minTarget` wide and high.
- Focus: each button shows the focus ring.

#### Tokens

- `color.scheme.surface`, `color.scheme.surfaceContainer`, `color.scheme.onSurface`, `color.scheme.onSurfaceVariant`
- `elevation.level0`, `elevation.level2`
- `typography.titleLarge` in weight 400
- `size.icon.medium`, `size.minTarget`

### Bottom navigation bar

#### Use

Use a bottom navigation bar to move between the top-level sections of the app. The home has four sections, with or without a selected convention, in this order: "Home", "Catches" (F9), "Requests" (F10, F11), and "Suits" (F4 to F7, F11). The scanner (F8), the tag screen (F7), and the forms that add and edit a suit (F4) open full screen above the bar. A change to the sections follows the [change process](#source-of-truth-and-changes).

Flows: every flow that has a top-level section.

#### Do not use

- Do not use the bar for fewer than three or more than five sections.
- Do not use the bar for an action. Use a [button](#button).
- Do not hide the bar when content scrolls.

#### Flutter widget

`NavigationBar` with `NavigationDestination` items, styled through `NavigationBarThemeData`. Labels use `NavigationDestinationLabelBehavior.alwaysShow`.

#### Content limits

- Three to five destinations.
- Each label is one short word, so it fits at 200% text scale.
- Each destination has an Outlined icon and a Filled icon for the selected state.

#### Variants

One.

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | `color.scheme.surfaceContainer` fill, `elevation.level2`. Outlined icon and label in `color.scheme.onSurfaceVariant`. | A tap opens the section. |
| Pressed | Pressed state layer on the destination | Not applicable |
| Focused | [Focus ring](#focus-ring) inside the edge of the destination | Enter or space opens the section. |
| Disabled | Not applicable | Not applicable |
| Loading | Not applicable | Not applicable |
| Error | Not applicable | Not applicable |
| Selected | Filled icon in `color.scheme.primary` on a `color.scheme.primaryContainer` pill. Bold label in `color.scheme.primary`. | The screen reader reads "selected". |

#### Accessibility

- Each destination is a tab with a selected state.
- The bold label and the change from the Outlined icon to the Filled icon are the non-color cues for selection.
- Touch target: each destination is at least `size.minTarget` wide and high.
- Focus: focus ring. The bar and the body of the screen are separate focus groups. See [Focus order](#focus-order).
- 200% text scale: labels stay on one line. #139 tests that they do not clip.

#### Tokens

- `color.scheme.surfaceContainer`, `color.scheme.primaryContainer`, `color.scheme.primary`, `color.scheme.onSurfaceVariant`
- `elevation.level2`
- `typography.labelMedium`, in weight 700 for the selected label
- `size.icon.medium`, `size.minTarget`

### Tabs

#### Use

Use tabs to switch between two or three closely related views inside one screen, for example "Received" and "Sent". Tabs are the one component with a single screen. #634 chose them for requests, and the shared theme styles them.

Screens: requests.

Flows: F10, F11.

#### Do not use

- Do not use tabs for top-level navigation. Use the [bottom navigation bar](#bottom-navigation-bar).
- Do not use tabs to filter a list. Use [chips](#chip).

#### Flutter widget

The TailTag widget `TailTagTabs`. It builds a Material `TabBar`, styled through `TabBarThemeData`. The widget adds the focus ring and the scroll at large text, which a theme cannot add.

#### Content limits

- Two tabs, or three tabs with no counts. Three tabs with counts do not fit a small phone.
- Each label is one word. An optional count follows it, for example "Received · 2".

#### Variants

One.

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | Bold label in `color.scheme.onSurfaceVariant`, with a thin divider under all tabs | A tap opens the view. |
| Pressed | Pressed state layer on the tab | Not applicable |
| Focused | [Focus ring](#focus-ring) around the label, inside the tab | Enter or space opens the view. |
| Disabled | Not applicable | Not applicable |
| Loading | Not applicable | Not applicable |
| Error | Not applicable | Not applicable |
| Selected | Label in `color.scheme.primary`, with a line under it | The screen reader reads "selected". |

#### Accessibility

- Each tab has the tab role and a selected state. The screen reader reads the count after the label, for example "Received, 2".
- The line under the label is the non-color cue for selection.
- Touch target: each tab is at least `size.minTarget` wide and high.
- 200% text scale: up to a text scale of 1.3, the tabs share the width equally. Above it, the tabs take the width of their labels and scroll sideways, so no label is cut off.

#### Tokens

- `color.scheme.primary`, `color.scheme.onSurfaceVariant`
- `color.scheme.outlineVariant` for the divider, which is decorative
- `typography.titleSmall` in weight 700
- `radius.large` for the pressed shape
- `spacing.sm` beside a label, or `spacing.lg` when the tabs scroll
- `size.minTarget`

### Count badge

#### Use

Use a count badge on a navigation icon to show how many items wait for player action, such as pending incoming catch requests.

Flows: F11.

#### Do not use

- Do not use a count badge for text status labels. Use a [badge](#badge).
- Do not show a count badge when the count is zero.

#### Flutter widget

`Badge.count`, styled through `BadgeThemeData`.

#### Content limits

- Positive integer counts only, capped at `99+`.

#### Variants

Numeric count badge (`Badge.count`).

#### States

| State | Look | Behavior |
|-------|------|----------|
| Normal | `color.scheme.error` fill with `color.scheme.onError` numeral | Informational only |
| Pressed | Not applicable | Not applicable |
| Focused | Not applicable | Not applicable |
| Disabled | Not applicable | Not applicable |
| Loading | Not applicable | Not applicable |
| Error | Not applicable | Not applicable |

#### Accessibility

- The count joins the surrounding destination semantics label.
- 200% text scale: the badge keeps its size, because a larger badge covers the icon. The screen reader still reads the count.
- Text contrast between `onError` and `error` is 5.44:1 in light and 6.85:1 in dark.

#### Tokens

- `color.scheme.error`, `color.scheme.onError`
- `typography.labelSmall`
