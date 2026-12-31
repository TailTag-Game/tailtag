# Store listing

This doc holds the text and settings for the public TailTag store listing on
Google Play. A store listing is the public app page that players see before
they install. The Play Console dashboard lists two setup steps that block the
first "Send app for review": the app category and contact details, and the
default store listing. The privacy answers and content rating answers live in
[privacy policy and store answers](privacy.md).

The App Store product page uses the same text when the owner prepares the first
App Store submission.

## Store settings

These fields are on the Play Console Store settings page.

| Field | Value |
| --- | --- |
| App or game | Game |
| Category | Casual, because it fits a collection game best |
| Tags | Optional |
| Contact email | `finn@finnthepanther.com`, the address that the homepage and the privacy policy already publish |
| Phone number | Empty |
| Website | `https://tailtag.app` (see [public homepage](homepage.md)) |

The owner entered these values in Play Console on 12-20-2026. The contact
details went live at once. The short and full descriptions below are saved
as a store listing draft until the images in [visual assets](#visual-assets)
exist.

## Short description

The limit is 80 characters. This text has 76.

```text
Spot fursuits at conventions, scan their TailTag, and build your collection.
```

## Full description

The limit is 4,000 characters. Play shows plain text, so the section titles use
capital letters for structure only.

```text
TailTag is a social game for furry conventions. Find fursuit characters around the convention, scan their TailTag, and add them to your collection.

HOW TO PLAY
- Join the convention you are attending.
- When you spot a fursuiter with a TailTag, open the scanner and point your camera at the tag.
- Tap Catch. Depending on the suit owner's settings, the catch goes straight into your collection or waits for the owner to approve it.
- Your collection keeps every suit you caught, grouped by convention.

FOR FURSUITERS
- Add your suits with a name, a photo, and a short bio.
- Each suit gets its own TailTag code. Print it or show it on your phone.
- Choose whether catches count right away or wait for your approval. You can review catch requests during the convention and for two days after it ends.
- If you replace a tag, the old printed and saved copies stop working.

SAFETY AND CONTROL
- Block a player from sending catch requests for your suits at a convention.
- Report a suit or a player from their profile. A real person reviews every report.
- The scanner uses your camera only to read tags. It saves no photos.
- TailTag never shares your location with other players.
- You can delete your account and your data from inside the app.

ABOUT TAILTAG
TailTag is a community project run by Finn the Panther. It is in an early test at participating conventions, so catching opens only while a convention is running in the game. TailTag is for players aged 18 and older.

Questions or feedback: finn@finnthepanther.com
Privacy policy: https://dev.tailtag.app/privacy/
```

## Before the owner publishes

The owner makes sure that each claim is still true on the day of submission.

| Claim | Source | Action if it changes |
| --- | --- | --- |
| "A real person reviews every report." | The report queue in the [operator console](operator-console.md) and the M10 monitor in [field beta operations](field-beta-operations.md) | Remove the sentence if nobody works the report queue |
| "Add your suits with a name, a photo, and a short bio." | The suit screens on `main`. The bio came with [#574](https://github.com/TailTag-Game/tailtag/issues/574). | Change the line if a suit field is added or removed |
| The privacy policy URL | The [store URLs](privacy.md#store-urls) table | Change it together with the other store URLs |
| No line about ads or purchases | The content rating answers say no digital purchases | Add "Free to play, with no ads and no in-app purchases." only if the Play ads declaration also says no ads |

Google Play metadata policy rejects rankings, testimonials, and keyword lists.
The text has none.

## Visual assets

The app icon is [`logo-play-512.png`](../design/brand/logo-play-512.png). The
owner uploads it when a build with the same launcher icon ships. The repository
has no other store images yet.

| Asset | Required | Rule |
| --- | --- | --- |
| App icon | Yes | 512 by 512 PNG |
| Feature graphic | Yes | 1024 by 500 PNG or JPEG |
| Phone screenshots | Yes | 2 to 8 PNG or JPEG images |
| Tablet screenshots | No | Up to 8 images |
| Foldable screenshots | No | 3 to 8 images |

## Keep the listing current

If a feature in the full description changes, the owner updates this doc in the
same change. Then the owner copies the new text into Play Console.
