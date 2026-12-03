import { test } from "node:test"
import assert from "node:assert/strict"
import { load } from "./qmljs.mjs"

const C = load("lib/PositionClock.js")
const T = "Pink Noise\u001fPRESIDENT\u001f"
const r = (kind, raw, o = {}) => ({ kind, raw, playing: true, rate: 1, tags: T, ...o })

// A clock on a track at 230 s, reported at t = 0.
function at230() {
  const s = C.create()
  C.reset(s, r("track", 230), 0)
  return s
}

test("without a previous the player's own count is shown", () => {
  const s = at230()
  assert.equal(C.position(s, 2000), 232)
  C.report(s, r("position", 50), 3000)          // a seek: news
  assert.equal(C.position(s, 3000), 50)
  C.report(s, r("state", 50, { playing: false }), 4000)
  assert.equal(C.position(s, 9000), 50)          // paused: frozen
  const fast = at230()
  C.report(fast, r("state", 230, { rate: 2 }), 0)
  assert.equal(C.position(fast, 1000), 232)
  C.report(fast, r("state", 230, { rate: 0 }), 0)
  assert.equal(C.position(fast, 1000), 231)      // no rate: 1x
})

test("Chromium's restart: counts from the press through the blank and the stale reports", () => {
  const s = at230()
  C.previous(s, T, 1000)
  assert.equal(C.position(s, 1000), 0)
  C.report(s, r("track", 231, { tags: "", playing: false }), 1040)   // blank, Stopped
  C.report(s, r("track", 231, { playing: false }), 1900)              // the same track again
  C.report(s, r("position", 231.1), 1900)                             // Seeked with the old position
  C.report(s, r("state", 231.1), 1900)                                // Playing
  assert.ok(Math.abs(C.position(s, 2900) - 1.04) < 1e-9)
  C.expire(s, 4000)
  assert.equal(s.pending, null)
  C.report(s, r("position", 231.1), 5000)        // stale again, after the window: kept
  assert.ok(Math.abs(C.position(s, 5000) - 3.14) < 1e-9)
  C.report(s, r("track", 231.1), 5000)           // re-sent late, same tags: kept
  assert.ok(Math.abs(C.position(s, 5000) - 3.14) < 1e-9)
  C.report(s, r("position", 3.2), 5000)          // the player's real count at last
  assert.equal(C.position(s, 5000), 3.2)
  assert.equal(s.stale, null)
  C.previous(s, T, 5000)
  C.report(s, r("track", 0, { tags: "Next\u001fA\u001f" }), 6000)    // the next track
  assert.equal(C.position(s, 6000), 0)
  assert.equal(s.offset, 0)
})

test("a player that reports the restart itself keeps its own count", () => {
  const s = at230()
  C.previous(s, T, 1000)
  C.report(s, r("position", 0), 1250)
  assert.equal(s.offset, 0)
  assert.equal(s.pending, null)
  assert.equal(C.position(s, 2250), 1)
})

test("a previous to the track before follows that track's own count", () => {
  const s = at230()
  C.previous(s, T, 1000)
  C.report(s, r("track", 0.2, { tags: "Before\u001fB\u001f" }), 1300)
  assert.equal(s.offset, 0)
  assert.equal(C.position(s, 1300), 0.2)
})

test("a player that ignores previous gets its own count back when the window ends", () => {
  const s = at230()
  C.previous(s, T, 1000)
  assert.equal(C.position(s, 2000), 1)
  C.expire(s, 1000 + C.WINDOW_MS - 1)
  assert.notEqual(s.pending, null)
  C.expire(s, 1000 + C.WINDOW_MS)
  assert.equal(C.position(s, 1000 + C.WINDOW_MS), 230 + (1000 + C.WINDOW_MS) / 1000)
  C.expire(s, 99999)                               // nothing pending: nothing to do
})

test("a seek from here ends the correction; a pause inside the window keeps the count", () => {
  const s = at230()
  C.previous(s, T, 1000)
  C.report(s, r("state", 231.2, { playing: false }), 2200)
  assert.ok(Math.abs(C.position(s, 9000) - 1.2) < 1e-9)
  C.seek(s, 10, 9000)
  assert.equal(C.position(s, 9000), 10)        // at once, before the player reports it
  assert.equal(s.pending, null)
  C.report(s, r("position", 10, { playing: false }), 9100)
  assert.equal(C.position(s, 9100), 10)
})

test("another track after the window ends the correction", () => {
  const s = at230()
  C.previous(s, T, 1000)
  C.report(s, r("position", 231.1), 1050)
  C.expire(s, 1000 + C.WINDOW_MS)
  C.report(s, r("track", 231.1, { tags: "Next\u001fA\u001f" }), 9000)
  assert.equal(s.offset, 0)
  assert.equal(C.position(s, 9000), 231.1)
})

test("only the player's own statement of the old position counts as stale", () => {
  const s = at230()
  C.previous(s, T, 1000)
  C.report(s, r("track", 231, { tags: "", playing: false }), 1000)   // the blank
  C.report(s, r("position", 231), 1040)          // Seeked with the old position
  C.report(s, r("state", 232.5), 2500)           // Quickshell's count from it
  assert.equal(s.stale, 231)
  C.expire(s, 1000 + C.WINDOW_MS)
  C.report(s, r("position", 231), 9000)          // asked again: the same old value
  assert.ok(Math.abs(C.position(s, 9000) - 7.96) < 1e-9)   // counted from 0 since playback resumed
})

test("a previous between tracks takes the next track's tags as its own", () => {
  const s = at230()
  C.previous(s, "", 1000)
  C.report(s, r("track", 231), 1500)             // the same track, now named
  assert.equal(s.pending.tags, T)
  assert.ok(Math.abs(C.position(s, 1500) - 0.5) < 1e-9)
})

test("a late but true restart report is the player's own; a second previous forgets the old stale value", () => {
  const s = at230()
  C.previous(s, T, 1000)
  C.report(s, r("position", 0.2), 2500)          // Seeked(0.2), 1.5 s after the press
  assert.equal(s.offset, 0)
  assert.equal(s.stale, null)
  const t = at230()
  C.previous(t, T, 1000)
  C.report(t, r("position", 230.5), 1040)
  C.previous(t, T, 60000)
  assert.equal(t.stale, null)
  C.report(t, r("position", 230.5), 60040)       // stated again, now as the stale value
  assert.equal(t.stale, 230.5)
})

test("a pause alone does not confirm a previous; a new track's first report ends the correction", () => {
  const s = at230()
  C.previous(s, T, 1000)
  C.report(s, r("state", 231.5, { playing: false }), 1500)   // a pause, nothing restarted
  C.expire(s, 1000 + C.WINDOW_MS)
  assert.equal(s.offset, 0)
  assert.equal(C.position(s, 9000), 231.5)
  const t = at230()
  C.previous(t, T, 1000)
  C.report(t, r("track", 231), 1500)
  C.expire(t, 1000 + C.WINDOW_MS)
  C.report(t, r("state", 0.1, { tags: "Next\u001fA\u001f" }), 9000)   // the next track, told by a state change first
  assert.equal(t.offset, 0)
  assert.equal(C.position(t, 9000), 0.1)
})

test("during a previous only the player's last statement counts as stale; any other position is news", () => {
  const s = at230()
  C.previous(s, T, 1000)                         // pressed at 231; last stated 230
  C.report(s, r("track", 231, { tags: "", playing: false }), 1100)   // blank: confirmed
  C.report(s, r("position", 90), 1500)           // a seek on the page
  assert.equal(s.pending, null)
  assert.equal(C.position(s, 1500), 90)
  const t = at230()
  C.previous(t, "", 1000)                        // between tracks
  C.report(t, r("state", 0, { tags: "", playing: false }), 1100)
  C.report(t, r("track", 754, { tags: "Episode\u001fA\u001f" }), 1500)
  C.report(t, r("position", 754), 1500)          // the episode resumes where it was
  C.expire(t, 1000 + C.WINDOW_MS)
  assert.ok(Math.abs(C.position(t, 9000) - 761.5) < 1e-9)
})

test("the stale value may be older than Quickshell's last count", () => {
  const s = at230()
  C.report(s, r("state", 240, { playing: false }), 10000)    // a pause: Quickshell's count
  C.report(s, r("state", 240), 11000)
  C.previous(s, T, 12000)                        // the player last stated 230
  C.report(s, r("track", 241, { tags: "", playing: false }), 12100)
  C.report(s, r("position", 230), 12200)         // Chromium repeats 230
  assert.equal(s.stale, 230)
  assert.ok(s.pending)
})

test("a track that resumes far past the press is news, whatever reports it", () => {
  const s = at230()
  C.previous(s, "", 1000)
  C.report(s, r("track", 754, { tags: "Episode\u001fA\u001f" }), 1500)   // only metadata
  assert.equal(s.pending, null)
  assert.equal(C.position(s, 2500), 755)
})

test("a restart confirmed without a stated position still knows the stale value", () => {
  const s = at230()
  C.previous(s, T, 1000)
  C.report(s, r("track", 231, { tags: "", playing: false }), 1100)
  C.report(s, r("track", 231), 1300)
  C.expire(s, 1000 + C.WINDOW_MS)
  assert.equal(s.stale, 230)
  C.report(s, r("position", 230), 5000)          // a late stale Seeked
  assert.ok(Math.abs(C.position(s, 5000) - 3.8) < 1e-9)   // paused 0.1–0.3 s in the blank
})

test("during a previous, half-arrived metadata is not another track", () => {
  const s = at230()
  C.previous(s, T, 1000)
  C.report(s, r("track", 231, { tags: "", playing: false }), 1100)
  C.report(s, r("state", 231, { tags: "Pink Noise\u001f\u001f" }), 1200)   // title only, so far
  assert.ok(s.pending)
  assert.equal(s.tags, T)
  C.report(s, r("track", 231), 1300)             // all of it
  assert.ok(s.pending)
})

test("a position equal to the count is Quickshell asked again, not the player", () => {
  const s = at230()
  C.report(s, r("position", 232), 2000)          // the count, asked again
  assert.equal(s.said, 230)
  C.previous(s, T, 3000)
  C.report(s, r("position", 233.2), 3200)        // the count again, mid-window
  assert.equal(s.stale, null)
  C.report(s, r("position", 230), 3300)          // the player's own stale value
  assert.equal(s.stale, 230)
})

test("during a previous a seek on the page to anywhere but the old position is news", () => {
  const s = C.create()
  C.reset(s, r("track", 0.2), 0)                 // the player last stated 0.2, at the start
  C.previous(s, T, 120000)                       // pressed at 120
  C.report(s, r("track", 120, { tags: "", playing: false }), 120100)
  C.report(s, r("position", 60), 121500)         // dragged to 1:00 on the page
  assert.equal(s.pending, null)
  assert.equal(C.position(s, 121500), 60)
})

test("a stale value near the start is not kept: a loop to 0 later is real", () => {
  const s = C.create()
  C.reset(s, r("track", 0.2), 0)
  C.previous(s, T, 120000)
  C.report(s, r("track", 120, { tags: "", playing: false }), 120100)
  C.report(s, r("track", 120), 120200)
  C.expire(s, 120000 + C.WINDOW_MS)
  assert.equal(s.stale, null)
})

test("after a restart, a partial re-send of the same track keeps the correction", () => {
  const s = at230()
  C.previous(s, T, 1000)
  C.report(s, r("track", 231, { tags: "", playing: false }), 1100)
  C.report(s, r("track", 231), 1200)
  C.expire(s, 1000 + C.WINDOW_MS)
  C.report(s, r("state", 235, { tags: "Pink Noise\u001f\u001f" }), 5000)   // album not in yet
  assert.ok(s.offset < -200)
})
