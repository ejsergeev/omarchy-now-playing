.pragma library

// How the shown track rides out what players do between tracks. Players blank
// their metadata for a moment, report Stopped, or hand the "active" role to
// another player and back; showing every such blip would hide the bar
// button, drop the cover and resize the popup. These decisions keep the shown
// track steady and let real changes through.

// A switch to another player must last this long before it shows.
var SWITCH_HOLD_MS = 400
// Blank metadata from a Playing or Paused player is held this long.
var BLANK_HOLD_MS = 2500
// From a Stopped player, only this long. Chromium sends the same thing for a
// closed tab and for a skip on YouTube Music (no track, no controls,
// Stopped); only a skip's next track follows, usually about 200 ms later.
// This holds 2.5 times that, so a skip rarely blinks and a closed tab goes
// quickly.
var STOPPED_HOLD_MS = 500
// A previous sent from here can take longer: one that restarts a track on
// YouTube Music blanks it for up to a second. A Stopped blank this soon
// after one is held this long.
var SKIP_WINDOW_MS = 3000
var SKIP_HOLD_MS = 1500
// A track that really has no art clears the previous cover after this.
var ART_CLEAR_MS = 2500
// A cover that failed to prepare or load is tried again this often, this far
// apart: browsers announce an art file before it is fully written.
var ART_RETRIES = 2
var ART_RETRY_MS = 1000
// Preparing a cover (scripts/prepare-art.sh) is given up after this: its
// steps stop themselves within 8 s (resolution and download) and 4 s (each
// ImageMagick run; a cold first one can take a couple of seconds), and
// ScriptRunner stops the whole run 2 s before it.
var PREPARE_TIMEOUT_MS = 20000
// Art this close to the app icon (RMSE, 0 is identical) is the placeholder.
var PLACEHOLDER_DISTORTION = 0.08

// What to do when the active player or its metadata changes. s:
//   hasPlayer  there is an active player
//   key        its key; shownKey the key of the player shown now
//   shownGone  the shown player has quit
//   explicit   the user just picked this player: no hold
//   liveMedia  the active player has a title or artist now
// Returns "waitSwitch" (hold before switching players), "apply" (show the
// active player's metadata now) or "waitBlank" (hold through a blank, for
// blankHoldMs). No player and a quit one apply at once.
function refreshAction(s) {
  if (s.hasPlayer && s.key !== s.shownKey && !s.shownGone && !s.explicit) return "waitSwitch"
  if (s.liveMedia || !s.hasPlayer || s.shownGone) return "apply"
  return "waitBlank"
}

// How long a blank is held before it shows. sinceSkipMs: since a skip was
// sent to this player from here (Infinity for none).
function blankHoldMs(stopped, sinceSkipMs) {
  if (!stopped) return BLANK_HOLD_MS
  return sinceSkipMs <= SKIP_WINDOW_MS ? SKIP_HOLD_MS : STOPPED_HOLD_MS
}

// Since the last skip sent from here to the player with key, in ms, or
// Infinity. skip: { key, real, at } (real: the player behind a proxy).
function sinceSkip(skip, key, now) {
  return skip && key && (skip.key === key || skip.real === key) ? now - skip.at : Infinity
}

// What to do with the cover once metadata applies. s:
//   liveArtUrl      the art the player announces now
//   artUrl          the art shown
//   rejectedArtUrl  a placeholder the player served instead of art
//   liveMedia       the player has a title or artist
// Returns "probe" (check the new art), "keep", "clear" (no track: clear at
// once) or "clearLater" (a track without art: clear after a grace period).
function artAction(s) {
  if (s.liveArtUrl !== "") return s.liveArtUrl !== s.artUrl && s.liveArtUrl !== s.rejectedArtUrl ? "probe" : "keep"
  return s.liveMedia ? "clearLater" : "clear"
}

// The identity of the track shown: a change resets rejected art and retries.
function trackIdentity(key, player) {
  return key + "\u001f" + (player ? (player.trackTitle || "") + "\u001f" + (player.trackArtist || "") : "")
}

// A probe verdict holds for one art file on one track of one player. A player
// may write the next track's art over the same file, so the track is part of
// the key; switching back to a source on the same track is a cache hit.
function probeKey(url, trackId) {
  return trackId + "\u001f" + url
}

// Whether a cover that failed to load for the n-th time gets another try.
function retryArt(failures) {
  return failures <= ART_RETRIES
}

// Whether the icon check (scripts/prepare-art.sh: a distortion, or nothing
// when it cannot tell) says the art is the app icon. Only a definite answer
// rejects; anything else shows the art.
function isPlaceholder(output) {
  var distortion = parseFloat(output)
  return isFinite(distortion) && distortion < PLACEHOLDER_DISTORTION
}
