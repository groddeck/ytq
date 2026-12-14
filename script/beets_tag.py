#!/usr/bin/env python3
"""Tag one downloaded MP3 with MusicBrainz metadata using beets' library.

Usage: beets_tag.py FILE [--artist A] [--title T] [--album AL] [--duration SECS]

Run with the interpreter from the beets venv. Never prompts. Prints exactly one
JSON line on stdout. {"matched": false, "reason": ...} means the file was left
untouched. On a confident match the file's tags are rewritten in place and the
JSON carries the canonical artist, album, year, track number and MB ids.
Always exits 0 so a tagging miss cannot fail the download job.
"""
import argparse
import json
import os
import shutil
import sys

MAX_DISTANCE = float(os.environ.get("YTQ_BEETS_MAX_DISTANCE", "0.2"))
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
DEFAULT_CONFIG = os.path.join(SCRIPT_DIR, "beets", "config.yaml")
DEFAULT_BEETS_DIR = os.path.expanduser("~/.config/ytq-beets")


def emit(payload):
    sys.stdout.write(json.dumps(payload) + "\n")
    sys.exit(0)


def load_beets(beets_dir, config_path):
    os.makedirs(beets_dir, exist_ok=True)
    dest = os.path.join(beets_dir, "config.yaml")
    if config_path and os.path.isfile(config_path) and os.path.abspath(config_path) != os.path.abspath(dest):
        shutil.copyfile(config_path, dest)
    os.environ["BEETSDIR"] = beets_dir
    from beets import config, metadata_plugins, plugins

    config.read(user=True, defaults=True)
    config["plugins"] = ["musicbrainz"]
    plugins.load_plugins()
    return metadata_plugins


def album_rank(ai, dist):
    """Lower sorts first: official albums, then single/EP releases, earliest."""
    types = [t.lower() for t in (ai.get("albumtypes") or [])] or [(ai.get("albumtype") or "").lower()]
    secondary = [t for t in types[1:] if t]
    return (
        round(float(dist), 2),
        0 if (ai.get("albumstatus") or "").lower() == "official" else 1,
        1 if secondary else 0,  # compilations, live, remix...
        0 if types and types[0] == "album" else 1,
        ai.get("original_year") or ai.get("year") or 9999,
        ai.get("year") or 9999,
    )


def find_match(item, artist, title, album, metadata_plugins):
    from beets.autotag.distance import track_distance

    albums = [a for a in (album, title) if a]
    seen = set()
    best = None
    for album_query in albums:
        for ai in metadata_plugins.candidates([item], artist, album_query, False):
            if ai.album_id in seen:
                continue
            seen.add(ai.album_id)
            scored = [(float(track_distance(item, t, incl_artist=True)), t) for t in ai.tracks]
            if not scored:
                continue
            dist, track = min(scored, key=lambda pair: pair[0])
            if dist > MAX_DISTANCE:
                continue
            key = album_rank(ai, dist)
            if best is None or key < best[0]:
                best = (key, dist, ai, track)
        if best is not None:
            break
    return best


def embed_cover(path, album_id):
    try:
        import requests
        from mediafile import Image, MediaFile

        response = requests.get(
            "https://coverartarchive.org/release/%s/front-500" % album_id,
            timeout=20,
            headers={"User-Agent": "ytq/1.0 (personal media server)"},
        )
        if response.status_code != 200 or not response.headers.get("content-type", "").startswith("image/"):
            return False
        media = MediaFile(path)
        media.images = [Image(data=response.content, desc="Front", type=3)]
        media.save()
        return True
    except Exception:
        return False


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("file")
    parser.add_argument("--artist")
    parser.add_argument("--title")
    parser.add_argument("--album")
    parser.add_argument("--duration", type=float)
    parser.add_argument("--beets-dir", default=DEFAULT_BEETS_DIR)
    parser.add_argument("--config", default=DEFAULT_CONFIG)
    args = parser.parse_args()

    try:
        metadata_plugins = load_beets(args.beets_dir, args.config)
        from beets.library import Item

        item = Item.from_path(args.file)
        if args.duration:
            item.length = args.duration
        artist = args.artist or item.artist
        title = args.title or item.title
        album = args.album or item.album
        if album and album.lower().startswith("unknown album"):
            album = None
        if not artist or not title:
            emit({"matched": False, "reason": "missing artist or title"})

        found = find_match(item, artist, title, album, metadata_plugins)
        if found is None:
            emit({"matched": False, "reason": "no confident MusicBrainz match for %s - %s" % (artist, title)})
        _, dist, ai, track = found

        item.update(track.merge_with_album(ai))
        item.try_write()
        art = embed_cover(args.file, ai.album_id)

        emit({
            "matched": True,
            "distance": round(dist, 3),
            "artist": ai.artist or item.albumartist or item.artist,
            "track_artist": item.artist,
            "album": ai.album,
            "year": ai.get("original_year") or ai.get("year"),
            "track": track.medium_index or track.index,
            "disc": track.medium,
            "disc_total": ai.get("mediums"),
            "title": track.title,
            "mb_trackid": track.track_id,
            "mb_albumid": ai.album_id,
            "cover_art": art,
        })
    except SystemExit:
        raise
    except Exception as error:  # never let tagging break a download
        emit({"matched": False, "reason": "beets error: %s: %s" % (type(error).__name__, error)})


if __name__ == "__main__":
    main()
