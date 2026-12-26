"""Import baked Quest Illustrated maps into Game Night's assets.

The maps are authored and rendered in the separate `quest-illustrated` project
(see its README). Each Game Night game has its own map, titled after the game
("Trivia Quest"). This script packages finished renders for the app:

  * <game>.webp         1920x1080 background (TV default)
  * <game>@2x.webp      3840x2160 background (served to 4K displays)
  * <game>-thumb.webp   640x360 preview for the setup screen
  * <game>.route.json   route polyline + stop positions for 30/40/50/60 moves
  * maps.json           catalog read by the app and the display page

The baked cartouche carries the island's own title ("Kingdom Quest"). The
script copies each render's HTML, swaps that one title text for the game's,
and re-shoots it with headless Chrome at 1x and 2x. Nothing else in the art
changes (the cartouche has a fixed width), and quest-illustrated is not
modified.

Usage (needs Pillow with WebP support and Chrome or Edge):

  python tool/import_quest_maps.py [path/to/quest-illustrated]

To give a game a different map or add a game: edit MAPS below and re-run.
The app and the display page read maps.json; no code changes are needed.
"""

import json
import os
import subprocess
import sys
import tempfile

from PIL import Image

# One map per game. `game` matches GameKind.name in lib/model/game_kind.dart.
MAPS = [
    {"game": "sprint", "title": "Sprint Quest", "render": "terrace/terrace-artistic-panorama",
     "subtitle": "The Hairpin Road to Stonecrest"},
    {"game": "charades", "title": "Charades Quest", "render": "african/african-diorama-panorama",
     "subtitle": "To the Great Enclosure"},
    {"game": "trivia", "title": "Trivia Quest", "render": "kingdom/kingdom-artistic7-panorama",
     "subtitle": "The Road to Highcrown"},
    {"game": "forbidden", "title": "Tabuu Quest", "render": "fen/fen-artistic-panorama",
     "subtitle": "The Long Causeway"},
]

CHROME = [
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "/usr/bin/google-chrome",
    "/usr/bin/chromium",
]

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "assets", "quest", "maps"))


def r1(v):
    return round(v, 1)


def slim_route(route, title, subtitle):
    """Keep what the board needs; round coordinates to keep the file small."""
    return {
        "id": route["id"],
        "title": title,
        "subtitle": subtitle,
        "width": route.get("width", 1920),
        "height": route.get("height", 1080),
        "view": route.get("view", "panorama"),
        "length": r1(route["length"]),
        "polyline": [[r1(x), r1(y), r1(s)] for x, y, s in route["polyline"]],
        "stops": {
            n: [{"x": r1(p["x"]), "y": r1(p["y"]), "k": round(p.get("k", 1), 3)} for p in pts]
            for n, pts in route["stops"].items()
        },
        "milestones": [{"name": m["name"], "t": m["t"]} for m in route.get("milestones", [])],
        "avoid": [[r1(v) for v in box] for box in route.get("avoid", [])],
    }


def shoot(html_path, png_path, scale, profile):
    chrome = next((c for c in CHROME if os.path.exists(c)), None)
    if not chrome:
        raise SystemExit("Chrome or Edge is needed to render the maps.")
    url = "file:///" + os.path.abspath(html_path).replace("\\", "/")
    subprocess.run([
        chrome, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--no-first-run",
        f"--user-data-dir={profile}", "--window-size=1920,1080",
        f"--force-device-scale-factor={scale}", "--virtual-time-budget=5000",
        "--allow-file-access-from-files", f"--screenshot={os.path.abspath(png_path)}", url,
    ], check=True, capture_output=True, timeout=240)


def save_webp(img, path, quality):
    img.save(path, "WEBP", quality=quality, method=6)
    return os.path.getsize(path)


def main(argv):
    src = argv[0] if argv else os.path.join(HERE, "..", "..", "..", "quest-illustrated")
    renders = os.path.join(src, "renders")
    os.makedirs(OUT, exist_ok=True)
    for old in os.listdir(OUT):
        if old.startswith("headrush"):
            continue  # made by e2e/build_night_map.mjs from the Trivia map
        os.remove(os.path.join(OUT, old))
    work = tempfile.mkdtemp(prefix="gn-quest-")
    profile = os.path.join(work, "chrome-profile")
    catalog = []
    for m in MAPS:
        base = os.path.join(renders, m["render"])
        with open(base + ".route.json", encoding="utf-8") as f:
            route = json.load(f)
        with open(base + ".html", encoding="utf-8") as f:
            html = f.read()
        needle = ">" + route["title"] + "</text>"
        if html.count(needle) != 1:
            raise SystemExit(f"{m['render']}: expected one cartouche title '{route['title']}'")
        html = html.replace(needle, ">" + m["title"] + "</text>")
        page = os.path.join(work, m["game"] + ".html")
        with open(page, "w", encoding="utf-8") as f:
            f.write(html)

        sizes = {}
        for scale, suffix, quality in [(1, "", 88), (2, "@2x", 82)]:
            png = os.path.join(work, f"{m['game']}{suffix}.png")
            shoot(page, png, scale, profile)
            img = Image.open(png).convert("RGB")
            sizes[f"{scale}x"] = save_webp(img, os.path.join(OUT, f"{m['game']}{suffix}.webp"), quality)
            if scale == 1:
                thumb = img.resize((640, 360), Image.LANCZOS)
                sizes["thumb"] = save_webp(thumb, os.path.join(OUT, m["game"] + "-thumb.webp"), 82)

        with open(os.path.join(OUT, m["game"] + ".route.json"), "w", encoding="utf-8") as f:
            json.dump(slim_route(route, m["title"], m["subtitle"]), f, separators=(",", ":"))
        milestones = route.get("milestones", [])
        catalog.append({
            "game": m["game"],
            "island": route["id"],
            "title": m["title"],
            "subtitle": m["subtitle"],
            "start": milestones[0]["name"] if milestones else "",
            "destination": milestones[-1]["name"] if milestones else "",
            "stops": sorted(int(n) for n in route["stops"]),
        })
        print(m["game"], m["render"], {k: f"{v / 1e6:.2f} MB" for k, v in sizes.items()})
    maps_json = os.path.join(OUT, "..", "maps.json")
    with open(maps_json, encoding="utf-8") as f:
        catalog += [m for m in json.load(f)["maps"] if m["game"] == "headrush"]
    with open(maps_json, "w", encoding="utf-8") as f:
        json.dump({"maps": catalog}, f, indent=2)
    print("wrote", len(catalog), "maps to", OUT)


if __name__ == "__main__":
    main(sys.argv[1:])
