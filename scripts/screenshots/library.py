#!/usr/bin/env python3
"""Makes the photo library that Klean's screenshots are taken with.

Every picture is free to use: photos are public domain (CC0 or the Public
Domain Mark), found through Openverse and listed in photos.json once chosen;
the screenshots, memes and the letter are drawn here or come from
Tests/SimulatorFixtures, which were drawn for Klean.

    python3 scripts/screenshots/library.py OUT_DIR

Writes the pictures to OUT_DIR/library and their sources to OUT_DIR/CREDITS.md.
Without photos.json (or with --search) it searches Openverse instead and
writes what it found to OUT_DIR/found.json, to be checked and pinned.
"""
import json
import re
import shutil
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
PINNED = HERE / "photos.json"
AGENT = "KleanScreenshots/1.0 (+https://github.com/evropiani/Klean)"
LICENCES = {"cc0": "CC0 1.0", "pdm": "Public Domain Mark 1.0"}

# One search per album Klean sorts into, so the sort plan has something
# in each. People are left out on purpose.
SEARCHES = [
    "golden retriever", "cat sleeping", "horse meadow",
    "pizza", "coffee cup", "fruit market",
    "mountain lake", "beach sunset", "forest path",
    "city street night", "cathedral", "bridge",
    "vintage car", "bicycle", "sailboat",
    "football stadium", "fireworks",
]


def get(url, tries=4):
    for attempt in range(tries):
        try:
            request = urllib.request.Request(url, headers={"User-Agent": AGENT})
            with urllib.request.urlopen(request, timeout=60) as response:
                return response.read()
        except Exception as error:  # noqa: BLE001 - retried, then raised
            if attempt == tries - 1:
                raise
            print(f"  retry {url}: {error}")
            time.sleep(3 * (attempt + 1))


def readable(name):
    """Some sources send names escaped ("Fr%E9", "%u0144"); turn them back."""
    name = re.sub(r"%u([0-9A-Fa-f]{4})", lambda m: chr(int(m.group(1), 16)), name)
    try:
        name = urllib.parse.unquote(name, errors="strict")
    except UnicodeDecodeError:
        name = urllib.parse.unquote(name, encoding="latin-1")
    return name.strip()


def search(query, want=3):
    params = urllib.parse.urlencode({
        "q": query, "license": "cc0,pdm", "category": "photograph",
        "size": "large", "mature": "false", "page_size": 20,
    })
    data = json.loads(get(f"https://api.openverse.org/v1/images/?{params}"))
    found = []
    for item in data.get("results", []):
        if item.get("license") not in LICENCES:
            continue
        if (item.get("width") or 0) < 1200 or (item.get("height") or 0) < 800:
            continue
        found.append({
            "query": query,
            "id": item["id"],
            "title": item.get("title") or "",
            "creator": readable(item.get("creator") or "") or "unknown",
            "license": item["license"],
            "source": item.get("source") or item.get("provider") or "",
            "page": item.get("foreign_landing_url") or "",
            "url": item["url"],
        })
        if len(found) == want:
            break
    return found


def save_photo(data, path):
    tmp = path.with_suffix(".download")
    tmp.write_bytes(data)
    with Image.open(tmp) as image:
        image = image.convert("RGB")
        image.thumbnail((2400, 2400))
        image.save(path, "JPEG", quality=88)
    tmp.unlink()


def font(size, bold=False):
    names = ["/System/Library/Fonts/SFNS.ttf", "/System/Library/Fonts/Helvetica.ttc",
             "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf" if bold else "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"]
    for name in names:
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def chat_screenshot(path):
    """A phone screenshot of a made-up chat (1179x2556, like an iPhone's)."""
    image = Image.new("RGB", (1179, 2556), "#F2F2F7")
    draw = ImageDraw.Draw(image)
    draw.text((80, 60), "9:41", fill="black", font=font(48, True))
    draw.rectangle((0, 150, 1179, 330), fill="#FFFFFF")
    draw.ellipse((60, 185, 170, 295), fill="#E8590C")
    draw.text((200, 205), "Climbing group", fill="black", font=font(52, True))
    lines = [
        (False, "Saturday still on?"),
        (True, "Yes! Meet at 9 at the car park"),
        (False, "I'll bring the rope and snacks"),
        (True, "Perfect. Weather looks great"),
        (False, "See you there"),
    ]
    y = 420
    for mine, text in lines:
        width = int(draw.textlength(text, font=font(46))) + 80
        x0 = 1179 - 60 - width if mine else 60
        draw.rounded_rectangle((x0, y, x0 + width, y + 120), radius=50,
                               fill="#0A84FF" if mine else "#FFFFFF")
        draw.text((x0 + 40, y + 32), text, fill="white" if mine else "black", font=font(46))
        y += 170
    draw.rounded_rectangle((60, 2330, 1119, 2440), radius=55, fill="#FFFFFF")
    image.save(path, "PNG")


def list_screenshot(path):
    """A phone screenshot of a made-up shopping list."""
    image = Image.new("RGB", (1179, 2556), "#FFFFFF")
    draw = ImageDraw.Draw(image)
    draw.text((80, 60), "9:41", fill="black", font=font(48, True))
    draw.text((80, 240), "Groceries", fill="black", font=font(96, True))
    items = ["Oat milk", "Tomatoes", "Basil", "Sourdough bread", "Lemons", "Olive oil", "Parmesan"]
    y = 440
    for index, item in enumerate(items):
        done = index in (1, 4)
        draw.ellipse((80, y, 150, y + 70), outline="#E8590C", width=6, fill="#E8590C" if done else None)
        draw.text((190, y + 6), item, fill="#8E8E93" if done else "black", font=font(54))
        draw.line((190, y + 110, 1179, y + 110), fill="#E5E5EA", width=3)
        y += 150
    image.save(path, "PNG")


def main():
    out = Path(sys.argv[1])
    library = out / "library"
    library.mkdir(parents=True, exist_ok=True)
    searching = "--search" in sys.argv or not PINNED.exists()

    if searching:
        photos = []
        for query in SEARCHES:
            try:
                results = search(query)
            except Exception as error:  # noqa: BLE001 - one search may fail
                print(f"search {query!r} failed: {error}")
                continue
            print(f"{query}: {len(results)}")
            photos.extend(results)
            time.sleep(1.5)
        (out / "found.json").write_text(json.dumps(photos, indent=2))
    else:
        photos = json.loads(PINNED.read_text())

    kept = []
    for index, photo in enumerate(photos, start=1):
        name = f"photo-{index:02d}.jpg"
        try:
            save_photo(get(photo["url"]), library / name)
        except Exception as error:  # noqa: BLE001 - skip a dead link
            print(f"skipped {photo['url']}: {error}")
            continue
        photo["file"] = name
        kept.append(photo)
    print(f"{len(kept)} photos")

    # Two extra copies at a lower size, for the Duplicates group.
    for photo in kept[:2]:
        with Image.open(library / photo["file"]) as image:
            image.thumbnail((1024, 1024))
            image.save(library / photo["file"].replace(".jpg", "-copy.jpg"), "JPEG", quality=80)

    fixtures = ROOT / "Tests" / "SimulatorFixtures"
    for name in ["saved-meme.png", "saved-letter.png", "lake-original.jpg"]:
        shutil.copy(fixtures / name, library / name)
    chat_screenshot(library / "screenshot-chat.png")
    list_screenshot(library / "screenshot-list.png")

    rows = ["# Photos in the screenshots", "",
            "Every photo below is in the public domain. The screenshots, memes and",
            "drawings were made for Klean.", ""]
    for photo in kept:
        title = photo["title"] or photo["query"]
        rows.append(f"- {title}, by {photo['creator']} ({LICENCES[photo['license']]}): {photo['page']}")
    (out / "CREDITS.md").write_text("\n".join(rows) + "\n")


if __name__ == "__main__":
    main()
