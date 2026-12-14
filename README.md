# YTQ = YouTube Queue

Search YouTube, queue tracks, extract MP3s with yt-dlp, and publish them to a remote Jellyfin library over ssh/rsync.

The live deployment is a Mac mini running the Sinatra web UI and a Resque extract worker under launchd. After a download, ytq optionally matches the track against MusicBrainz (via beets) and, on a confident hit, writes proper tags and publishes with Lidarr-style paths.

## Requirements

- Ruby 3.3+ (`brew install ruby`) — Gemfile.lock needs this for current gems (e.g. excon 1.13)
- Redis (`brew install redis`)
- yt-dlp and ffmpeg (`brew install yt-dlp ffmpeg`)
- Bundler 4 (`gem install bundler`)

## Setup and run

Clone this repo, then:

```
bundle install
cp .env.example .env   # fill in Jellyfin URL, API key, SSH target
foreman start
```

The web UI listens on port 5300. `QUEUE=extract bundle exec rake resque:work` is the extract worker.

On the Mac mini, `./script/install-mac-service.sh` installs LaunchAgents `com.ytq.web` and `com.ytq.extract` (always-on, KeepAlive). After a `git pull` on the mini, restart those agents; do not deploy from this repo's CI.

### Jellyfin

Copy `.env.example` to `.env` (gitignored). The extract worker loads it via `AppEnv`:

| Variable | Default | Purpose |
| --- | --- | --- |
| `JELLYFIN_URL` | — | Jellyfin base URL for `/Library/Refresh` |
| `JELLYFIN_API_KEY` | — | API token |
| `JELLYFIN_SSH` | `ubuntu@jellyfin` | rsync/ssh target |
| `JELLYFIN_SSH_KEY` | `~/.ssh/ec2` | SSH identity |
| `JELLYFIN_MUSIC_ROOT` | `/mnt/media/music` | Remote library root |

Unmatched tracks publish as `Artist/Album/Title [youtubeid].mp3`. MusicBrainz matches use `Artist/Album (Year)/NN - Title.mp3`.

## MusicBrainz tagging (beets)

After yt-dlp writes the MP3 and before Jellyfin publish, `AudioExtractJob` calls `BeetsTagger`, which runs `script/beets_tag.py` with the beets **library** (not `beet import`). The helper is non-interactive, always prints one JSON line, and always exits 0. A miss, timeout, or any error logs a warning and the download continues with the YouTube tags and original path.

A real check of the helper turned "Yesterday (Remastered 2009)" by The Beatles into Help! (1965), track 13, with MB ids, in about 12s (MusicBrainz rate limit). Distance threshold is 0.2.

### venv on the Mac mini

Homebrew Python is broken on the mini. Use the uv-managed 3.12 venv (already present in production):

```
uv venv ~/.local/share/ytq/beets-venv --python 3.12
~/.local/share/ytq/beets-venv/bin/pip install 'beets==2.15.0' requests
```

`beets` pulls in `mediafile`. The committed config is `script/beets/config.yaml` (the `musicbrainz` plugin **must** be listed or there are zero candidates). At runtime the helper copies it into `~/.config/ytq-beets/config.yaml`.

### Env vars

| Variable | Default | Purpose |
| --- | --- | --- |
| `YTQ_BEETS` | `1` | Set `0` / `false` / `off` to skip tagging |
| `YTQ_BEETS_PYTHON` | `~/.local/share/ytq/beets-venv/bin/python` | Interpreter that has beets 2.15 |
| `YTQ_BEETS_TIMEOUT` | `90` | Seconds before the helper is SIGTERM then SIGKILL |
| `YTQ_BEETS_DIR` | `~/.config/ytq-beets` | Writable beets `BEETSDIR` (config copy + caches) |
| `YTQ_BEETS_CONFIG` | `script/beets/config.yaml` | Committed config overlay |
| `YTQ_BEETS_MAX_DISTANCE` | `0.2` | Max beets track distance to accept (read by the helper) |

If the interpreter or helper is missing, tagging is skipped automatically — safe to pull on a machine without the venv.

Put overrides in `.env` on the mini (the Resque worker loads it). Then restart `com.ytq.extract`.

## Specs

```
bundle exec rspec
```

yt-dlp and Redis/Resque are stubbed; you do not need a live Redis or yt-dlp for the suite. The beets helper is not imported in Ruby specs — match/fallback paths stub a fake helper process.

## Original jukebox notes

The same app began as a laptop YouTube jukebox (search, queue, play locally with mplayer). Search now uses yt-dlp instead of the Google API. Playback jobs still exist but the Mac mini path is extract → catalog → Jellyfin.
