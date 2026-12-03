import QtQuick
import "../lib/MediaModel.js" as MediaModel
import "../lib/PositionClock.js" as Clock

// One player's position, as lib/PositionClock.js keeps it: the player's own
// count, corrected after a previous that Chromium misreports. The service
// keeps one for every player, listening whether or not it is shown, so a
// correction stays right through a look at another source or a media key
// pressed with the popup closed. Its state lives in store, by player key,
// so a correction outlives the clock: the service builds the clocks anew
// whenever a player comes or goes.
QtObject {
  id: clock

  required property var player
  required property var store   // player key -> state (lib/PositionClock.js)

  // Something changed what position() returns other than by time passing.
  signal changed()

  readonly property string key: MediaModel.playerKey(player)
  property var state: Clock.create()

  function position() {
    return player && player.positionSupported ? Clock.position(state, Date.now()) : 0
  }

  function reading(kind) {
    var p = player
    return {
      kind: kind,
      // Without a position, the clock's own count: nothing new.
      raw: p && p.positionSupported ? p.position : Clock.rawNow(state, Date.now()),
      playing: !!p && p.isPlaying,
      rate: p ? p.rate : 1,
      tags: MediaModel.hasShownTrack(p) ? MediaModel.trackTags(p) : "",
    }
  }

  function report(kind) {
    Clock.report(state, reading(kind), Date.now())
    changed()
  }

  // A previous was sent to this player; tags: its track before, "" if it
  // was between tracks.
  function previous(tags) {
    if (!player || !player.positionSupported) return
    Clock.previous(state, tags, Date.now())
    windowEnd.interval = Clock.WINDOW_MS
    windowEnd.restart()
    changed()
  }

  // The service has let this clock go; a new one owns the state now.
  function retire() {
    watch.enabled = false
    windowEnd.stop()
  }

  function seek(seconds) {
    Clock.seek(state, seconds, Date.now())
  }

  Component.onCompleted: {
    var kept = key ? store[key] : undefined
    if (!kept) {
      Clock.reset(state, reading("track"), Date.now())
      if (key) store[key] = state
      return
    }
    state = kept
    report("state")                 // whatever happened while no clock listened
    if (state.pending) {
      windowEnd.interval = Math.max(0, state.pending.at + Clock.WINDOW_MS - Date.now())
      windowEnd.restart()
    }
  }

  readonly property Connections watch: Connections {
    target: clock.player
    ignoreUnknownSignals: true
    function onPostTrackChanged() { clock.report("track") }
    function onIsPlayingChanged() { clock.report("state") }
    function onRateChanged() { clock.report("state") }
    function onPositionChanged() { clock.report("position") }
    function onPositionSupportedChanged() { clock.report(clock.player.positionSupported ? "position" : "state") }
  }

  readonly property Timer windowEnd: Timer {
    interval: Clock.WINDOW_MS
    onTriggered: {
      // A timer may fire a little early; the window has ended all the same.
      var pending = clock.state.pending
      Clock.expire(clock.state, pending ? Math.max(Date.now(), pending.at + Clock.WINDOW_MS) : Date.now())
      clock.changed()
    }
  }
}
