.pragma library

// Where the shown source is in its track. Quickshell counts on from the last
// position a player reported, which is right for most players. Chromium
// (YouTube Music) gets one case wrong: a previous late in a track restarts
// it, and Chromium blanks the track for up to a second, sends it again, and
// reports the old position as current, over and over. After a previous sent
// from here, the clock counts from 0 instead, and keeps that correction
// until the player says something new: another track, or a position away
// from its own count (a seek).
//
// The state is a plain object, changed in place:
//   raw, rawAt, playing, rate  the player's last report and when (ms)
//   said                       the last position the player itself stated
//                              (other reports carry Quickshell's count)
//   tags                       the track it was about (MediaModel.trackTags)
//   offset                     added to the player's count
//   stale                      the old position the player repeats, or null
//   pending                    a previous being followed: { tags, at, said,
//                              count, confirmed }; said and count: the
//                              player's last statement and its count at the
//                              press, which its stale report repeats;
//                              confirmed once the player blanks the track or
//                              sends it again, as a restart does

// After a previous, the player's reports are read as its answer this long.
var WINDOW_MS = 3000
// A report up to this past the clock's own count is the player stating
// the restart itself (Chromium's stale position is far past it).
var AGREE_S = 1
// A report this far from the player's own count is news, not a repeat.
var NEWS_S = 2
// A report this close to the stale position is that position repeated.
var REPEAT_S = 0.5
// A position report this close to the running count is Quickshell's own
// count (something asked it again), not the player stating anything.
var COUNT_S = 0.05

function create() {
  return { raw: 0, rawAt: 0, said: 0, playing: false, rate: 1, tags: "", offset: 0, stale: null, pending: null }
}

// The player's own count now.
function rawNow(s, now) {
  return s.raw + (s.playing ? (now - s.rawAt) / 1000 * s.rate : 0)
}

// The position to show now, in seconds.
function position(s, now) {
  return Math.max(0, rawNow(s, now) + s.offset)
}

// kind: the report's, as read (see report). A track's tags are taken from
// track reports only: metadata arrives piece by piece, and Quickshell tells
// of the track once it is all in.
function sample(s, r, kind, now) {
  s.raw = r.raw
  s.rawAt = now
  s.playing = r.playing
  s.rate = r.rate > 0 ? r.rate : 1
  if (kind === "position") s.said = r.raw
  if (r.tags && kind === "track") s.tags = r.tags
}

// Forgets any correction.
function clear(s) {
  s.offset = 0
  s.stale = null
  s.pending = null
}

// A player seen for the first time: start from what it reports. r: { raw,
// playing, rate, tags }.
function reset(s, r, now) {
  clear(s)
  s.tags = ""
  sample(s, r, r.kind, now)
  s.said = r.raw
}

// A previous was sent to the shown source, about the track tagged tags (""
// if it was between tracks). A previous lands near 0 either way (the track
// restarts, or the one before starts), so the clock counts from 0 at once.
function previous(s, tags, now) {
  expire(s, now)
  s.stale = null
  var count = rawNow(s, now)
  s.offset = -count
  s.pending = { tags: tags, at: now, said: s.said, count: count, confirmed: false }
}

// A seek to target seconds sent from here: the count goes on from there,
// and the player's own report of it is the truth.
function seek(s, target, now) {
  clear(s)
  s.raw = target
  s.said = target
  s.rawAt = now
}

// Ends the window after a previous once it has passed. A player that did not
// restart the track in it ignored the previous: its own count was right.
function expire(s, now) {
  if (!s.pending || now - s.pending.at < WINDOW_MS) return
  if (!s.pending.confirmed) clear(s)
  // No position stated in the window: the one it may still repeat is its
  // last before the press.
  // One near the start is the restart itself, nothing to hide.
  else if (s.stale === null && s.said > NEWS_S) s.stale = s.said
  s.pending = null
}

// Whether a position stated during a previous is the player's stale one:
// its last statement, or its count at the press.
function stalePosition(p, raw) {
  return Math.abs(raw - p.said) <= REPEAT_S || Math.abs(raw - p.count) <= AGREE_S
}

// A report from the player. r: { kind ("track", "state" or "position"),
// raw (its position), playing, rate, tags ("" between tracks) }.
function report(s, r, now) {
  expire(s, now)
  var expected = rawNow(s, now)
  var shown = expected + s.offset
  // While paused the count is the last report, and a repeat of it can be
  // the player's: only a running count is told apart.
  var asked = r.kind === "position" && s.playing && Math.abs(r.raw - expected) <= COUNT_S
  var kind = asked ? "state" : r.kind
  var p = s.pending
  // Pressed between tracks: the next one says (once its metadata is in).
  if (p && p.tags === "" && kind === "track") p.tags = r.tags
  if (p) {
    if (kind === "track" && r.tags !== "" && r.tags !== p.tags) {
      clear(s)                                 // another track: its own count
    } else if (kind === "position" && r.raw <= shown + AGREE_S) {
      clear(s)                                 // the player reports the restart itself
    } else if (kind === "position" ? !stalePosition(p, r.raw) : r.raw > p.count + AGREE_S + (now - p.at) / 1000 * s.rate) {
      // Not the old position, nor a count from it: a seek, or a resume.
      clear(s)
    } else {
      if (r.tags === "" || kind === "track") p.confirmed = true
      // The old position as the player states it (other reports carry
      // Quickshell's count from it).
      if (kind === "position" && s.stale === null) s.stale = r.raw
      s.offset = shown - r.raw                 // keep counting from the press
    }
  } else if (kind === "track" && r.tags !== "" && r.tags !== s.tags) {
    clear(s)                                   // another track
  } else if (s.stale !== null && Math.abs(r.raw - s.stale) <= REPEAT_S) {
    s.offset = shown - r.raw                   // the stale position again
  } else if (Math.abs(r.raw - expected) > NEWS_S) {
    clear(s)                                   // a seek, or the player's real count
  }
  sample(s, r, kind, now)
}
