# Klean

An iPhone app that sorts your photo and video library into albums and suggests what to delete: screenshots, memes, screen recordings and duplicates.

Everything runs on the phone. Klean has no server and no account, and nothing is uploaded. When it opens, it loads its announcements from evropiani.com (or kultr.cc if that can't be reached); nothing about you or your photos is sent.

<p>
  <img src="docs/screenshots/1-library.jpg" width="19%" alt="The library">
  <img src="docs/screenshots/2-organize.jpg" width="19%" alt="A sort plan">
  <img src="docs/screenshots/3-cleanup.jpg" width="19%" alt="Clean Up">
  <img src="docs/screenshots/4-duplicates.jpg" width="19%" alt="Duplicates">
  <img src="docs/screenshots/5-dark-library.jpg" width="19%" alt="The library in dark mode">
</p>

The photos in the screenshots are in the public domain ([credits](docs/screenshots/CREDITS.md)).

## What it does

**Sort into albums.** Pick a few items in the library grid, or sort everything. Klean analyses the items, then shows a plan: which albums they would go into, which of those albums already exist and which would be created. You can untick whole albums or single items before anything changes. Items are *added* to albums; nothing is moved, copied or removed from where it is.

If you already have an album with a matching name (for example "Food" or "Essen" for Klean's "Food & Drink"), yours is used instead of creating a second one.

**New album ideas.** With Apple Intelligence, the sort plan also offers albums Klean doesn't have built in, such as "Game Night" for photos of chess and board games, or "Music" for guitars and pianos. They start unticked; tick the ones you want and they are created with the rest. The model is only told which things your photos show and how often (labels from step 2), never the photos themselves, and it can only group those things. Klean drops any name that matches a built-in album or one of yours, and any idea with fewer than three photos. Turn it off in Settings → Suggest New Albums.

**Preview.** Press and hold any photo or video for a larger look; videos play in a loop. Sound follows the ring/silent switch and doesn't stop music that is playing.

**Suggest what to delete.** The Clean Up tab lists:

| Group | How items are found | Ticked in advance? |
|---|---|---|
| Screenshots | iOS flags screenshots taken on this phone. Screenshots sent to you by others are recognised by how they look. | Your own: yes. Received ones: no. |
| Screen Recordings | iOS flags them. | Yes |
| Memes | Pictures that did not come from a camera and carry a caption, confirmed by Apple Intelligence when available. | Only the confident ones |
| Duplicates | Copies of the same picture, even at different sizes, and pictures that look almost the same. The best copy is kept. | Only exact copies |

Nothing is deleted until you choose it and confirm in the dialog iOS shows. Deleted items stay in Recently Deleted for 30 days. Favorites are never suggested, and "Keep" removes an item from the suggestions for good. Klean follows changes made in Photos, and checks once more right before deleting that each item is still what it was suggested as: the last copy of a picture is never suggested as a duplicate.

**Go through unsorted items.** Items Klean could not place in an album are listed in two places:

- **Clean Up → Unsorted:** everything Klean has analysed but could not place, leaving out anything already in one of your own albums or listed in a group above.
- **After a sort:** the "items left unsorted" row in the plan, and the "Go Through Unsorted Items" button once the sort is done.

Tick items, then **Delete** them (iOS asks you to confirm) or **Keep** them, which leaves them where they are and stops listing them. Nothing is ticked for you. Settings → "Suggest Kept Items Again" brings kept items back.

## How it decides

Each item goes through up to three steps, and stops at the first one that settles it:

1. **What the library already knows.** Screenshots, screen recordings and selfies are labelled by iOS. No analysis needed.
2. **Apple's image analysis (Vision).** Classifies what the picture shows, finds faces and text, and fingerprints it for duplicate detection. A few hundredths of a second per item.
3. **Apple Intelligence.** For items step 2 could not settle (is this a meme? which album?), Klean shows the picture to the on-device language model and asks. This takes seconds per item, so it only runs on the unclear ones by default, and the step can be skipped. With "File into My Own Albums" on, the model may also choose albums you created yourself.

Videos are sorted by their poster frame.

Duplicates are found in two steps: a rough fingerprint finds the few items that may be copies, then those are compared closely (64 × 64 cells of brightness, plus colours; for videos a frame from the middle too). Only what is the same in every cell counts as an exact copy.

Results are cached, so each item is analysed once, and again after it was edited. They stay on the iPhone and are left out of its backups. A first scan of a large library takes a while; later scans only look at new and edited items. In the simulator step 2 ran at about three items a second. It has not been timed on an iPhone yet.

## Requirements

- An iPhone with iOS 26 or later. Step 3 needs iOS 27 and a device that supports Apple Intelligence; without it the app works with steps 1 and 2.
- To install it: either a Mac with Xcode, or the unsigned `.ipa` from this repository's Releases page together with a tool that signs and installs it (see below). On a Mac, **use Xcode 27 or later**: built with Xcode 26, the app works but leaves step 3 out, because that SDK cannot pass pictures to the model. Settings shows whether step 3 is included.

## Installing on your iPhone

1. On the Mac, clone this repository and open `Klean.xcodeproj` in Xcode.
2. Select the **Klean** target, open **Signing & Capabilities**, and choose your Apple ID under **Team**. If Xcode reports the bundle identifier as taken, change it to something of your own.
3. On the iPhone, turn on **Settings → Privacy & Security → Developer Mode**, then connect it to the Mac.
4. Choose the iPhone as the run destination and press **Run**.
5. With a free Apple ID, the first launch is blocked until you trust yourself as a developer under **Settings → General → VPN & Device Management**.
6. When Klean asks for photo access, choose **Full Access**. With limited access it cannot see or create albums.

With a free Apple ID the app stops opening after 7 days; running it again from Xcode renews it. A paid Apple Developer membership removes that limit.

### Without a Mac: the .ipa

The Releases page has an `.ipa` built by GitHub Actions with Xcode 27. It is **not signed**, because signing needs an Apple developer certificate that this repository does not hold, and an iPhone refuses to install an unsigned app. A sideloading tool on a Windows or Mac computer can sign it with your own Apple ID and install it; the same 7-day limit applies with a free Apple ID.

To publish a new one, run the **Release** workflow from the Actions tab and give it a version number. What changed goes in `.github/release-notes/v<version>.md` and, for the page Klean shows after an update, in `WhatsNew.releases` (`Klean/Views/WhatsNewView.swift`).

## Project layout

```
Klean/
  Core/        Sorting rules. Plain Swift, no Apple frameworks.
  Services/    Photo library access, image analysis, Apple Intelligence, caching.
  Views/       SwiftUI screens.
  Support/     A debug-only self-check used by the simulator test.
Tests/         Unit tests for Core, and helpers for the simulator check.
Package.swift  Lets Core be built and tested without Xcode.
```

The rules live in `Klean/Core` and are worth knowing if you want to tune behaviour:

- `LabelMap.swift` maps the image classifier's 1,303 labels to albums.
- `MemeScorer.swift` holds the meme evidence and thresholds.
- `Classifier.swift` combines everything into "which album, and suggest deleting or not".
- `DuplicateFinder.swift` groups pictures that may be copies, and `PictureDetail.swift` compares them closely.

## Tests

```
swift test
```

runs the Core tests on macOS or Linux. They cover the sorting rules, meme scoring, duplicate detection, album matching and the choice of what to ask Apple Intelligence.

GitHub Actions runs these tests and builds the app on every push, and runs them again before a release is published.

The app is built twice: with Xcode 27, whose SDK is the only one that can compile step 3, and with Xcode 26, to make sure it still builds without that step. The Xcode 27 build fails if step 3 did not make it into the app.

There is also a **Simulator check**, started by hand from the Actions tab (it uses several macOS minutes). It fills a simulator's library with the pictures and the clip in `Tests/SimulatorFixtures`, launches the app in a self-check mode that sorts the library with nobody touching it, and verifies the result: the meme is filed and suggested for deletion, the letter goes to Documents, the smaller copy of the duplicated photo is ticked and the one with a boat drawn into it is not, a copy with a heart or without its better copy is not suggested, and the missing albums are created. It also saves a picture of each screen.

### What has and has not been tried

| | Status |
|---|---|
| Real iPhone | Tried on an iPhone in December 2026: it works. |
| Sorting rules | Covered by the unit tests. |
| App builds | Yes, with Xcode 27.2 and with Xcode 26.6. |
| App runs: reads the library, finds the meme and the duplicate, files the letter, creates albums | Yes, in the simulator check. |
| Albums chosen by what a photo shows (pets, food, people and so on) | Not tried. The simulator's image classifier returns the same placeholder labels for every picture, so this needs a real iPhone. |
| Step 3, Apple Intelligence | Compiles against Apple's iOS 27 SDK, but has never run: the simulator has no Apple Intelligence, so this needs a real iPhone. |
| New album ideas | Checking and filling the ideas, and creating the album, tested in the simulator check with a stand-in for the model. The model's own suggestions need a real iPhone. |
| Video preview | The player loads, plays and loops the test clip in the simulator check. The long-press gesture itself is not automated. |
| Unsorted list and Keep | Yes, in the simulator check: the right items are listed, and keeping one takes it off the list. |
| Deleting | Not exercised automatically, because iOS's confirmation dialog needs a person. |
