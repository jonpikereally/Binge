#!/usr/bin/env python3
"""A stand-in TMDB server, for trying Binge's artwork without a real TMDB key.

    python3 scripts/tmdb-stand-in.py          listens on http://127.0.0.1:8799

then start Binge pointed at it (see README → Artwork):

    open -a Binge --args -TMDBTestServer http://127.0.0.1:8799 -TMDBTestKey binge-test-key-0000

It knows Doctor Who, Severance and The Office (US and UK); every other search
finds a show called "Home", which Binge should ignore. The only key it accepts
is the made-up "binge-test-key-0000"; any other gets TMDB's 401 (BG-501 in
Binge). Pictures are drawn on the fly and say "TMDB" on them, or "WRONG" for
shows Binge should not pick, so they're easy to tell apart from frame grabs.
Needs Pillow (python3 -m pip install pillow). Each request is printed.
"""

import io
import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

from PIL import Image, ImageDraw, ImageFont

GOOD_KEY = "binge-test-key-0000"
FONT = "/System/Library/Fonts/Supplemental/Arial Bold.ttf"

SEARCH = {
    "doctor who": [
        {"id": 121, "name": "Doctor Who", "first_air_date": "1963-11-23", "poster_path": "/p-dw1963.jpg", "origin_country": ["GB"]},
        {"id": 57243, "name": "Doctor Who", "first_air_date": "2005-03-26", "poster_path": "/p-dw2005.jpg", "origin_country": ["GB"]},
    ],
    "severance": [
        {"id": 95396, "name": "Severance", "first_air_date": "2022-02-17", "poster_path": "/p-severance.jpg", "origin_country": ["US"]},
    ],
    "the office": [
        {"id": 2996, "name": "The Office", "first_air_date": "2001-07-09", "poster_path": "/p-office-uk.jpg", "origin_country": ["GB"]},
        {"id": 2316, "name": "The Office", "first_air_date": "2005-03-24", "poster_path": "/p-office-us.jpg", "origin_country": ["US"]},
    ],
}
# Anything else finds a show with a different name, which Binge should ignore.
OTHER = [{"id": 1, "name": "Home", "first_air_date": "2019-01-01", "poster_path": "/p-wrong.jpg"}]

SEASONS = {
    "57243/1": [(1, "/s-dw-1x01.jpg")],
    "95396/1": [(1, "/s-sev-1x01.jpg")],
    "2316/1": [(1, "/s-office-1x01.jpg"), (2, None)],   # no still for episode 2
    "2316/2": [(1, "/s-office-2x01.jpg")],
}

PICTURES = {
    "p-dw1963": ("WRONG\nDoctor Who\n1963", (90, 90, 90)),
    "p-dw2005": ("TMDB\nDoctor Who\n2005", (20, 60, 140)),
    "p-severance": ("TMDB\nSeverance", (20, 110, 110)),
    "p-office-uk": ("WRONG\nThe Office\nUK", (90, 90, 90)),
    "p-office-us": ("TMDB\nThe Office\nUS", (150, 90, 20)),
    "p-wrong": ("WRONG\nHome", (90, 90, 90)),
    "s-dw-1x01": ("TMDB STILL\nDoctor Who 1x01", (30, 70, 160)),
    "s-sev-1x01": ("TMDB STILL\nSeverance 1x01", (20, 120, 120)),
    "s-office-1x01": ("TMDB STILL\nThe Office 1x01", (160, 100, 30)),
    "s-office-2x01": ("TMDB STILL\nThe Office 2x01", (170, 80, 40)),
}


def picture(name):
    text, colour = PICTURES[name]
    size = (500, 750) if name.startswith("p-") else (1920, 1080)
    image = Image.new("RGB", size, colour)
    draw = ImageDraw.Draw(image)
    font = ImageFont.truetype(FONT, size[0] // 9)
    draw.multiline_text((size[0] / 2, size[1] / 2), text, font=font, fill="white", anchor="mm", align="center", spacing=20)
    out = io.BytesIO()
    image.save(out, "JPEG", quality=85)
    return out.getvalue()


class Handler(BaseHTTPRequestHandler):
    def reply(self, status, body, kind="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def key_ok(self, query):
        bearer = self.headers.get("Authorization", "")
        return query.get("api_key", [""])[0] == GOOD_KEY or bearer == f"Bearer {GOOD_KEY}"

    def do_GET(self):
        url = urlparse(self.path)
        query = parse_qs(url.query)
        path = url.path

        if path.startswith("/t/p/"):
            name = path.rsplit("/", 1)[-1].removesuffix(".jpg")
            if name in PICTURES:
                return self.reply(200, picture(name), "image/jpeg")
            return self.reply(404, {"status_message": "No such image"})

        if not path.startswith("/3/"):
            return self.reply(404, {"status_message": "Not TMDB"})
        if not self.key_ok(query):
            return self.reply(401, {"status_code": 7, "success": False,
                                    "status_message": "Invalid API key: You must be granted a valid key."})

        if path == "/3/authentication":
            return self.reply(200, {"success": True, "status_code": 1, "status_message": "Success."})
        if path == "/3/search/tv":
            wanted = query.get("query", [""])[0].strip().lower()
            return self.reply(200, {"page": 1, "results": SEARCH.get(wanted, OTHER)})
        if path.startswith("/3/tv/") and "/season/" in path:
            parts = path.split("/")          # ['', '3', 'tv', id, 'season', n]
            episodes = SEASONS.get(f"{parts[3]}/{parts[5]}")
            if episodes is None:
                return self.reply(404, {"status_code": 34, "status_message": "The resource you requested could not be found."})
            return self.reply(200, {"episodes": [{"episode_number": n, "still_path": p} for n, p in episodes]})
        return self.reply(404, {"status_code": 34, "status_message": "The resource you requested could not be found."})

    def log_message(self, fmt, *args):
        line = self.requestline.replace(GOOD_KEY, "<test key>")
        sys.stdout.write(f"{self.log_date_time_string()}  {line}  → {args[1] if len(args) > 1 else ''}\n")
        sys.stdout.flush()


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8799
    print(f"Stand-in TMDB on http://127.0.0.1:{port}  (test key: {GOOD_KEY})", flush=True)
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
