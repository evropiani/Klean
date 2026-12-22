#!/usr/bin/env python3
"""Helpers for the simulator check in CI.

Note: the app's report leaves out fields that have no value, so a missing
"album" or "suggestedForDeletion" means "none".

pick-device   Reads `xcrun simctl list devices available -j` on stdin and
              prints the identifier of an iPhone on the newest iOS runtime.
verify FILE   Reads the report the app wrote in self-check mode and fails if
              the app did not sort the test library the way it should.

The test library is the simulator's stock photos plus the pictures and the clip
in Tests/SimulatorFixtures. The pictures are recognised by their pixel size,
because the simulator renames files as it imports them.
"""

import json
import re
import sys


def pick_device():
    devices = json.load(sys.stdin)["devices"]

    def version(runtime):
        # "com.apple.CoreSimulator.SimRuntime.iOS-26-5" -> (26, 5). Some
        # runtime names carry more after the numbers (a device model, for
        # instance), which is ignored.
        numbers = re.match(r"((?:\d+-?)+)", runtime.rsplit("iOS-", 1)[1]).group(1)
        return tuple(int(part) for part in numbers.strip("-").split("-"))

    runtimes = [r for r in devices if "SimRuntime.iOS-" in r and devices[r]]
    if not runtimes:
        sys.exit("no iOS simulator runtime with devices")
    newest = max(version(r) for r in runtimes)
    # Several runtimes can share the newest version: the general one, and
    # ones made for a single new device model. Prefer the general one.
    candidates = sorted((r for r in runtimes if version(r) == newest), key=len)
    iphones = [d for r in candidates for d in devices[r] if d["name"].startswith("iPhone")]
    if not iphones:
        sys.exit("no iPhone simulator on iOS %s" % ".".join(map(str, newest)))
    # A Pro Max if there is one; never a folding model, whose two screens
    # confuse the screenshot command.
    plain = [d for d in iphones if not re.search(r"Duo|Fold", d["name"])] or iphones
    preferred = [d for d in plain if "Pro Max" in d["name"]] or plain
    print(preferred[0]["udid"])


def verify(path):
    report = json.load(open(path))
    print(json.dumps({k: v for k, v in report.items() if k != "items"}, indent=2))

    by_size = {}
    for item in report["items"]:
        facts = (item.get("record") or {}).get("f") or {}
        by_size[(facts.get("pixelWidth"), facts.get("pixelHeight"))] = item
        signals = (item.get("record") or {}).get("s") or {}
        print(
            "%-22s %5sx%-5s album=%-12s delete=%-10s ticked=%-5s meme=%.2f text=%s lines=%s faces=%s labels=%s"
            % (
                item.get("filename"),
                facts.get("pixelWidth"),
                facts.get("pixelHeight"),
                item.get("album"),
                item.get("suggestedForDeletion"),
                item.get("preselected"),
                item.get("memeScore") or 0,
                signals.get("ta"),
                signals.get("tl"),
                signals.get("fc"),
                [label["i"] for label in signals.get("l", [])],
            )
        )

    problems = []

    def expect(condition, message):
        if not condition:
            problems.append(message)

    expect(report["itemCount"] >= 5, "the library should hold at least the five test pictures")
    expect(report["analysedCount"] == report["itemCount"], "every item should have been analysed")
    expect(not report["failedAlbums"], "no album should have failed: %s" % report["failedAlbums"])

    meme = by_size.get((640, 520))
    expect(meme is not None, "the meme picture should be in the library")
    if meme:
        expect(meme.get("album") == "Memes", "the meme should be filed under Memes, got %s" % meme.get("album"))
        expect(meme.get("suggestedForDeletion") == "meme", "the meme should be suggested for deletion")

    letter = by_size.get((1000, 1400))
    expect(letter is not None, "the letter picture should be in the library")
    if letter:
        expect(letter.get("suggestedForDeletion") is None, "the letter must not be suggested for deletion")
        expect(letter.get("album") == "Documents", "the letter should be filed under Documents, got %s" % letter.get("album"))

    for size in [(1600, 1200), (800, 600), (1400, 1050)]:
        photo = by_size.get(size)
        expect(photo is not None, "the %sx%s lake picture should be in the library" % size)
        if photo:
            expect(photo.get("suggestedForDeletion") is None, "a lake picture is not junk")

    suggestions = {group["reason"]: group for group in report["suggestions"]}
    expect(suggestions["meme"]["itemCount"] == 1, "exactly one meme should be suggested")
    small = by_size.get((800, 600))
    edited = by_size.get((1400, 1050))
    original = by_size.get((1600, 1200))
    if small and edited and original:
        copy_name, edited_name, original_name = (i.get("filename") for i in (small, edited, original))
        expect(
            suggestions["duplicate"]["filenames"] == [copy_name, edited_name],
            "the smaller lake copy and then the one with a boat should be listed as duplicates: %s"
            % suggestions["duplicate"]["filenames"],
        )
        expect(suggestions["duplicate"]["preselectedCount"] == 1, "only the true copy should be ticked")
        check = report["duplicates"]
        print("\nduplicates:", json.dumps(check, indent=2))
        expect(check["ticked"] == [copy_name], "the true copy should be the one ticked, not the one with a boat")
        expect(check["heartWorked"], "iOS should have let the check add a heart")
        expect(copy_name not in check["listedWithHeart"], "a copy with a heart must not be suggested")
        expect(check["listedAfterwards"] == check["listed"], "without the heart it should be listed again")
        expect(check["betterCopies"] == [original_name], "the largest lake picture should be the one kept")
        expect(check["stillFine"] == [copy_name], "with the better copy there, the extra one may be deleted")
        expect(not check["stillFineWithoutBetterCopy"], "without the better copy, nothing may be deleted as a duplicate")
        expect(edited_name not in check["listedWithoutBetterCopy"], "without the better copy, the largest one left is kept")

    # The Unsorted list: items with no album that are not listed elsewhere.
    # In the simulator the classifier labels nothing with confidence, so the
    # stock photos and the original lake picture land here; the meme and the
    # letter were filed, and the lake copy is listed under Duplicates.
    unsorted = report.get("unsorted", [])
    print("\nunsorted:", unsorted)
    print("kept from unsorted:", report.get("keptFromUnsorted"), "-> after:", report.get("unsortedAfterKeep"))
    copy = by_size.get((800, 600))
    if original:
        expect(original.get("filename") in unsorted, "the original lake picture has no album, so it should be unsorted")
    for item, what in [(meme, "meme"), (letter, "letter"), (copy, "lake copy")]:
        if item:
            expect(item.get("filename") not in unsorted, "the %s is accounted for elsewhere, so it must not be unsorted" % what)
    kept = report.get("keptFromUnsorted")
    expect(kept is not None, "there should have been an unsorted item to keep")
    if kept is not None:
        expect(
            report.get("unsortedAfterKeep") == [n for n in unsorted if n != kept],
            "keeping an item should take exactly that item off the Unsorted list",
        )

    # The long-press preview's player, on the 2-second test clip.
    video = report.get("video")
    print("\nvideo:", video)
    expect(video is not None, "the test clip should be in the library and be checked")
    if video:
        expect(video.get("loaded"), "the preview should load the video")
        position, duration = video.get("positionAfterWait", 0), video.get("duration", 0)
        expect(position > 0.2, "the video should play: it was at %.2fs" % position)
        expect(position < duration - 0.05, "the video should loop: after waiting past its end it was at %.2fs of %.2fs" % (position, duration))
        expect(video.get("loops", 0) >= 1, "the video should have started over at least once, not %s" % video.get("loops"))

    # Album ideas, with a stand-in for the language model that names one
    # album for the most common label.
    ideas = report.get("ideas", [])
    print("ideas:", ideas, "| added to the first:", report.get("ideaAlbumAdded"))
    expect(len(ideas) == 1, "the stand-in proposal should become exactly one idea")
    if ideas:
        names = ideas[0]["filenames"]
        if original:
            expect(original.get("filename") in names, "the original lake picture should be in the idea")
        for item, what in [(meme, "meme"), (copy, "extra lake copy")]:
            if item:
                expect(item.get("filename") not in names, "the %s is suggested for deletion, so it must not be put in a new album" % what)
        expect(report.get("ideaAlbumAdded") == len(names), "every picture of the idea should have been added to its album")
        expect(report["albumsAfterwards"].get(ideas[0]["title"]) == len(names), "the idea's album should exist and hold its pictures")

    albums = report["albumsAfterwards"]
    expect(albums.get("Memes") == 1, "the Memes album should exist and hold one item: %s" % albums)
    expect(albums.get("Documents") == 1, "the Documents album should exist and hold one item: %s" % albums)
    expect(report["albumsCreated"] >= 2, "the missing albums should have been created")

    if problems:
        print("\nFAILED:")
        for problem in problems:
            print(" -", problem)
        sys.exit(1)
    print("\nAll checks passed.")


if __name__ == "__main__":
    if len(sys.argv) >= 2 and sys.argv[1] == "pick-device":
        pick_device()
    elif len(sys.argv) == 3 and sys.argv[1] == "verify":
        verify(sys.argv[2])
    else:
        sys.exit(__doc__)
