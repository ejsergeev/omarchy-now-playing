<div align="center">

# Now Playing

**A Now Playing button and popup for the [Omarchy](https://omarchy.org) bar.**

One icon in the bar. One click for everything that is playing: artwork,
timeline, transport, per-app volume and every media source on the machine.

[![Omarchy plugin](https://img.shields.io/badge/Omarchy-shell%20plugin-1a1b26?style=flat-square)](https://plugins.omarchy.org)
[![Quickshell](https://img.shields.io/badge/Quickshell-QML-41cd52?style=flat-square)](https://quickshell.org)
[![MPRIS](https://img.shields.io/badge/MPRIS-any%20player-7aa2f7?style=flat-square)](https://specifications.freedesktop.org/mpris-spec/latest/)
[![Languages](https://img.shields.io/badge/languages-50-e0af68?style=flat-square)](#translations)
[![License: MIT](https://img.shields.io/badge/license-MIT-9ece6a?style=flat-square)](LICENSE)

<img src="docs/screenshots/popup.png" alt="The Now Playing popup with artwork, timeline, transport and volume" width="460">

</div>

## Features

- **One quiet icon.** ▶ while something plays, ❚❚ when nothing does. It follows
  the source that is actually sounding, so looking at another source in the
  popup never changes it.
- **Everything in one popup.** Cover art, title, artist and album; a seek bar
  with elapsed and remaining time; previous, play/pause and next; shuffle and
  repeat when the player supports them.
- **Per-app volume.** The slider drives the player's own PipeWire stream, so it
  works for browsers too, whose MPRIS volume is ignored. Your system volume is
  left alone.
- **Every source.** Spotify, cliamp, mpv, VLC, browsers, anything that speaks
  MPRIS. Rows stay in a fixed order; ▶ on a row plays that source and leaves
  the rest as they are, as macOS does.
- **Covers that never blink.** The next cover decodes off screen and fades in
  over the old one. The app icon Chromium serves as "art" between tracks is
  recognised and skipped.
- **Steady through skips.** Players blank their metadata for a moment between
  tracks (YouTube Music even reports Stopped); the popup, the track and the
  source list ride that out instead of jumping or closing.
- **Three ways to show a cover.** Click the cover to step through the cover
  itself, a duotone in your theme's colours, and the ASCII spectrum. The
  choice applies to every source and is kept across restarts.
- **An ASCII spectrum when there is no art.** An LED-style analyser fills the
  cover box, shaped by the track's name and dancing while it plays.
- **Keyboard first.** Opens with a key and drives entirely from the keyboard.
- **Feels like Omarchy.** Built on Omarchy's own `KeyboardPanel` and
  `BarIconButton`, follows the theme live, honours `omarchy toggle animations`,
  and speaks all 50 Omarchy languages.

## Screenshots

| Artwork and controls | Duotone in the theme's colours |
|---|---|
| <img src="docs/screenshots/popup.png" alt="Popup with the cover art" width="400"> | <img src="docs/screenshots/duotone.png" alt="Popup with the cover as a duotone in the theme's colours" width="400"> |

| ASCII spectrum (and tracks without art) | Several sources |
|---|---|
| <img src="docs/screenshots/ascii.png" alt="Popup with the ASCII spectrum in the cover box" width="400"> | <img src="docs/screenshots/sources.png" alt="Popup listing several media sources" width="400"> |

<p align="center"><img src="docs/screenshots/bar.png" alt="The Now Playing icon in the Omarchy bar" width="400"></p>

## Install

```bash
omarchy plugin add https://github.com/ejsergeev/omarchy-now-playing.git --enable
```

Omarchy asks where on the bar to put it; the right section, next to audio,
works well. Then turn off the built-in media widget so the media keys reach
this plugin:

```bash
omarchy plugin disable omarchy.media
```

Update with `omarchy plugin update io.github.ejsergeev.now-playing`, remove with
`omarchy plugin remove io.github.ejsergeev.now-playing`.

### Requirements

Everything ships with Omarchy:

- **ImageMagick** (`magick`) prepares every cover for display and spots
  placeholder art. Without it, the spectrum shows instead of covers.
- **curl** downloads covers that players give as web addresses. Without it,
  those tracks show the spectrum. Covers are only downloaded from public
  addresses: a player that serves its art from this computer or the local
  network over HTTP shows the spectrum instead.

## Usage

### In the bar

| Action | Result |
|---|---|
| Left click | open the popup |
| Right click | play / pause what is playing |
| Middle click | next track |
| `Super` `Ctrl` `1…9` | open the popup by its position in the bar |

For a fixed key, add a binding to `~/.config/hypr/bindings.lua`. Keycode 58 is
`M` on any keyboard layout:

```lua
o.bind("SUPER + CTRL + code:58", "Now Playing", { panel = "io.github.ejsergeev.now-playing" })
```

### In the popup

| Key | Action |
|---|---|
| `Space` / `Enter` | play / pause |
| `←` / `→` (`h` / `l`) | previous / next track |
| `↑` / `↓` (`k` / `j`) | player volume ±5% |
| `,` / `.` | seek −10 s / +10 s |
| `m` | mute the player |
| `s` | shuffle |
| `r` | repeat: off → all → one |
| `Tab` / `Shift` `Tab` | next / previous source |
| `Esc` | close |

Letter keys act by their letter on Latin layouts (Dvorak, Colemak, …) and by
their place on the keyboard on any other layout (Russian, Greek, …), so they
work without switching layout.

With the mouse: click the cover to switch between the cover, the duotone and
the spectrum. In the source list, each row names the app playing it; click a
row to show that source (playback is unchanged); its ▶ plays it and its ❚❚
pauses it, leaving the other sources as they are, so two can play at once, as
on macOS. The popup returns to what is playing every time it opens.

## How it works

| Piece | What it does |
|---|---|
| `Service.qml` | All state, once per shell: tracks MPRIS players, picks the active and the playing source, holds the shown track, per-app volume, and answers the `media` IPC target used by the media keys. |
| `BarWidget.qml` | The bar icon on each monitor. Its popup (`components/NowPlayingPopup.qml`) is built the first time it opens. |
| `components/` | The popup's parts, and the service's helpers: `TrackDisplay` holds metadata through the brief blanks players send between tracks and checks new covers; `SourceWatch` keeps a source in the list through such a blank; `ScriptRunner` runs the scripts, each under `timeout`, which stops all its processes if it hangs; `Preferences` keeps the cover style. |
| `lib/` | The logic, as plain JavaScript with no QML in it: which player to show and act on, streams, the hold rules, cover styles, the spectrum, the keys. Tested in Node. |
| `scripts/prepare-art.sh` | Makes every new cover safe to show before Qt sees it: downloads a web address (only while the popup is open; HTTP(S) only, to public addresses only, every redirect checked before it connects, with curl's startup file ignored, at most 10 MiB, name lookups and download within 8 seconds), takes a local file of at most 20 MiB, and has ImageMagick, with memory, size and time limits, turn a PNG, JPEG, WebP or GIF into a PNG of at most 512 px in a private cache. It also measures how close local art is to the player's own icon: a near match is Chromium's placeholder, not a cover. |
| `scripts/public-address.awk` | Decides which addresses a download may go to: public ones only, never loopback, private, link-local, multicast or reserved space. |
| `shaders/` | The duotone shader, with its compiled `.qsb` (rebuilt by `tools/build-shaders.sh`). |
| `i18n/` | One catalog per Omarchy language. |

Volume goes to the player's PipeWire stream rather than MPRIS, because browsers
report an MPRIS volume they never apply.

The plugin keeps one thing on disk: the chosen cover style in
`~/.local/state/omarchy-now-playing/preferences.json`. Prepared covers are
kept in `$XDG_RUNTIME_DIR/omarchy-now-playing/art`, which lives in memory: the
32 used last, gone at logout. Version 1.1.0 also cached app icons in
`${XDG_CACHE_HOME:-~/.cache}/omarchy-now-playing/icons`; nothing reads them
any more, and the folder can be deleted.

## Translations

Strings live in `i18n/<lang>.json`, one file for each of Omarchy's 50
languages, and follow **Setup › Language** live. Shared terms (play, pause,
mute…) reuse Omarchy's own wording. The rest, including the playful names for
where a track is (*Needle drop*, *In the groove*, *Encore*), are machine
translations that native speakers have not reviewed yet. Corrections are very
welcome. Times use the language's own numerals, and right-to-left languages are
mirrored.

## Development

```bash
git clone https://github.com/ejsergeev/omarchy-now-playing.git
ln -s "$PWD/omarchy-now-playing" ~/.config/omarchy/plugins/io.github.ejsergeev.now-playing
omarchy plugin validate "$PWD/omarchy-now-playing"
omarchy plugin enable io.github.ejsergeev.now-playing
```

After editing, run `omarchy restart shell` to load the change.

`tools/lint.sh` runs every check the plugin is held to: qmllint, shellcheck
(`pacman -S shellcheck`), that the compiled shaders match their sources
(`pacman -S qt6-shadertools`), the unit tests with coverage (Node, no packages),
the translation and structure checks, and `omarchy plugin validate`.
`node bench/selection.bench.mjs` and `node bench/spectrum.bench.mjs` time the
hot paths, and `tools/measure.py` measures the plugin inside the running
shell with silent fake players. [docs/METRICS.md](docs/METRICS.md) has the
metrics, the targets and the current numbers.

## Credits

Started from Omarchy's built-in `omarchy.media` widget, whose MPRIS service it
still builds on; that part is © David Heinemeier Hansson, under Omarchy's MIT
license. Licensed under the [MIT License](LICENSE), which carries both notices.
