pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import qs.Commons
import "components"
import "lib/Display.js" as Display
import "lib/Actions.js" as Actions
import "lib/CoverStyle.js" as CoverStyle
import "lib/MediaModel.js" as MediaModel
import "lib/Streams.js" as Streams

// The plugin's state, one per shell and shared by the bar on every monitor:
// which player plays and which one the popup shows (lib/MediaModel.js), the
// track held steady for display with its cover, the shown
// player's volume, and the `media` IPC target the media keys reach.
Item {
  id: root

  property var shell: null   // set by the host

  readonly property Translations strings: Translations { directory: Qt.resolvedUrl("i18n") }
  readonly property Metrics metrics: Metrics {}
  readonly property Preferences preferences: Preferences {}

  // ── players and streams ─────────────────────────────────────────────────

  readonly property var players: Mpris.players ? Mpris.players.values : []
  readonly property var playersByKey: MediaModel.indexByKey(players)
  readonly property var playbackStreams: Streams.playbackStreams(Pipewire.nodes ? Pipewire.nodes.values : [])
  readonly property var streamsByPlayer: Streams.streamsByPlayer(players, playbackStreams)

  PwObjectTracker { objects: root.playbackStreams }

  // ── which player ────────────────────────────────────────────────────────

  // The player picked last: in the source list, by Tab, or by acting on it.
  property string preferredPlayerKey: ""
  // A player picked in the popup stays shown while paused, until it closes.
  property string pinnedPlayerKey: ""
  // The source that played last, for the bar and the keys when nothing plays.
  property string lastPlayingKey: ""
  // The last previous sent from here: { key, real, at }; real: the player
  // behind playerctld when it went through the proxy, else key. A Stopped
  // blank soon after is that previous restarting the track, not a closed
  // tab (lib/TrackHold.js).
  property var lastSkip: ({ key: "", at: 0 })
  property var playOrder: ({})     // key -> serial (MediaModel.playOrder)
  property int playSerial: 0

  // What is actually sounding. The bar button follows it, so looking at a
  // paused source in the popup never changes the button.
  readonly property var playingPlayer: MediaModel.playingPlayer(players, playOrder, streamsByPlayer)
  // What the popup shows.
  readonly property var activePlayer: MediaModel.activePlayer({
    players: players, byKey: playersByKey, streams: streamsByPlayer, playing: playingPlayer,
    preferredKey: preferredPlayerKey, pinnedKey: pinnedPlayerKey, lastPlayingKey: lastPlayingKey, held: heldSources,
  })
  readonly property string activeKey: MediaModel.playerKey(activePlayer)
  // What the bar button and the global keys act on: what plays, else what
  // played last while it can still play (a browser tab left Stopped with
  // no track cannot), never a source only looked at in the popup.
  readonly property var lastPlayer: playersByKey[lastPlayingKey] || null
  readonly property var controlPlayer: playingPlayer
    || (Actions.canHandleAction(lastPlayer, "play") ? lastPlayer : null)
    || activePlayer
  // The popup's source list, in a fixed order. Sources between tracks keep
  // their row under the track they showed last: key -> { title, artist }.
  property var heldSources: ({})
  readonly property var sourcePlayers: MediaModel.sourceRows(players, heldSources)

  onPlayingPlayerChanged: if (playingPlayer && !MediaModel.isProxyPlayer(playingPlayer)) lastPlayingKey = MediaModel.playerKey(playingPlayer)
  onPlayersChanged: syncPlayOrder()
  Component.onCompleted: syncPlayOrder()

  function syncPlayOrder() {
    var next = MediaModel.playOrder(players, playOrder, playSerial)
    if (preferredPlayerKey && !next.alive[preferredPlayerKey]) preferredPlayerKey = ""
    if (pinnedPlayerKey && !next.alive[pinnedPlayerKey]) pinnedPlayerKey = ""
    playSerial = next.serial
    playOrder = next.order
    for (const key in clockStates)
      if (!next.alive[key]) delete clockStates[key]
  }

  Instantiator {
    model: root.players
    delegate: SourceWatch {
      lastSkip: root.lastSkip
      onPlayingChanged: root.syncPlayOrder()
      onHeld: function(key, track) { root.holdSource(key, track) }
      onReleased: function(key) { root.releaseSource(key) }
    }
  }

  function holdSource(key, track) {
    var next = Object.assign({}, heldSources)
    next[key] = track
    heldSources = next
  }

  function releaseSource(key) {
    if (!(key in heldSources)) return
    var next = Object.assign({}, heldSources)
    delete next[key]
    heldSources = next
  }

  // ── what the popup shows ────────────────────────────────────────────────

  readonly property var iconNames: MediaModel.iconNames(activePlayer, desktopIcon(activePlayer))

  // Every player's position (components/PositionClock.qml), by key; the
  // shown source's is the popup's.
  property var clocks: ({})
  readonly property PositionClock positionClock: clocks[activeKey] || null
  // Their states, kept while the player lives (pruned in syncPlayOrder).
  readonly property var clockStates: ({})

  Instantiator {
    model: root.players
    delegate: PositionClock {
      required property var modelData
      player: modelData
      store: root.clockStates
    }
    onObjectAdded: function(index, clock) { root.setClock(clock as PositionClock, true) }
    onObjectRemoved: function(index, clock) { root.setClock(clock as PositionClock, false) }
  }

  function setClock(clock, alive) {
    if (!clock) return
    if (!alive) clock.retire()
    if (alive && !clock.key) return
    var next = Object.assign({}, clocks)
    if (alive) next[clock.key] = clock
    else for (const key in next) if (next[key] === clock) delete next[key]
    clocks = next
  }

  readonly property TrackDisplay display: TrackDisplay {
    player: root.activePlayer
    playersByKey: root.playersByKey
    lastSkip: root.lastSkip
    iconNames: root.iconNames
    prepareScript: root.scriptPath("prepare-art.sh")
    // Private to the user: the runtime directory, else the user's cache.
    artDir: (Quickshell.env("XDG_RUNTIME_DIR")
      || Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/omarchy-now-playing/art"
    fetchAllowed: root.openPopups > 0
    metrics: root.metrics
  }

  // Popups open now, on any monitor: remote covers download only while one
  // is open.
  property int openPopups: 0

  function popupShown(shown) {
    openPopups = Math.max(0, openPopups + (shown ? 1 : -1))
  }

  function desktopIcon(player) {
    var entry = player ? player.desktopEntry : ""
    if (!entry) return ""
    var found = DesktopEntries.heuristicLookup ? DesktopEntries.heuristicLookup(entry) : DesktopEntries.byId(entry)
    return found ? found.icon : ""
  }

  function scriptPath(name) {
    return Display.localPath(Qt.resolvedUrl("scripts/" + name))
  }

  // ── volume of the shown player ──────────────────────────────────────────

  readonly property PlayerVolume volume: PlayerVolume {
    player: root.activePlayer
    streams: root.streamsByPlayer[root.activeKey] || []
  }

  // ── popup actions ───────────────────────────────────────────────────────

  // The popup closed: next time it opens on what is playing.
  function clearPin() {
    pinnedPlayerKey = ""
  }

  // Shows a player in the popup, playback unchanged.
  function selectPlayer(key) {
    if (!MediaModel.hasShownTrack(playersByKey[key])) return false
    preferredPlayerKey = key
    pinnedPlayerKey = key
    return true
  }

  // An explicit pick shows at once, without the hold for player switches.
  function showSource(key) {
    display.explicit = true
    if (selectPlayer(key)) display.refresh()
    else display.explicit = false
  }

  function cycleSource(direction) {
    if (sourcePlayers.length > 1) showSource(MediaModel.playerKey(MediaModel.cycle(sourcePlayers, activePlayer, direction)))
  }

  // ▶ plays a source and shows it; ❚❚ pauses it. Other sources are left as
  // they are, as macOS does: two can play at once.
  function toggleSource(key) {
    var player = playersByKey[key]
    if (!player) return
    if (player.isPlaying) {
      runAction("pause", false, key)
      return
    }
    if (Actions.performAction(player, "play")) showSource(key)
  }

  // Previous or next on the shown source.
  function skipTrack(action) {
    if (activePlayer) runAction(action, false, activeKey)
  }

  // A click on the cover: the next way to show covers, kept for all sources.
  function cycleCoverStyle() {
    preferences.setCoverStyle(CoverStyle.next(preferences.coverStyle))
  }

  function toggleShuffle() {
    if (activePlayer && activePlayer.shuffleSupported) activePlayer.shuffle = !activePlayer.shuffle
  }

  function cycleRepeat() {
    if (activePlayer && activePlayer.loopSupported)
      activePlayer.loopState = Display.nextLoopState(activePlayer.loopState, MprisLoopState.None, MprisLoopState.Playlist, MprisLoopState.Track)
  }

  // ── global actions ──────────────────────────────────────────────────────

  function runAction(action, showFeedback, targetKey) {
    var player = Actions.actionPlayer({
      players: players, byKey: playersByKey, playing: playingPlayer, control: controlPlayer, active: activePlayer, order: playOrder,
    }, action, targetKey)
    var key = MediaModel.playerKey(player)
    var feedback = Actions.actionFeedback(action, player)
    var before = MediaModel.trackSignature(player)
    var tags = MediaModel.hasShownTrack(player) ? MediaModel.trackTags(player) : ""
    var handled = Actions.performAction(player, action)
    // An action on another source (a row, the bar button) doesn't move the
    // popup off a source the user picked.
    if (handled && key && (!pinnedPlayerKey || pinnedPlayerKey === key)) preferredPlayerKey = key
    if (handled && action === "previous") {
      // Through playerctld: the player behind it restarts, and the proxy
      // shows it. Both are followed.
      const real = MediaModel.playerKey(MediaModel.realPlayer(players, player))
      lastSkip = { key: key, real: real, at: Date.now() }
      if (clocks[key]) clocks[key].previous(tags)
      if (real !== key && clocks[real]) clocks[real].previous(tags)
    }
    if (showFeedback && handled && (action === "next" || action === "previous"))
      osd.showAfterTrackChange(strings.t(feedback.label), feedback.icon, player, before)
    else if (showFeedback)
      osd.showSoon(strings.t(feedback.label), feedback.icon, player)
    return handled
  }

  // The source keys: the next or previous source by name. transferPlayback
  // also moves playback to it.
  function switchSource(delta, transferPlayback) {
    var list = MediaModel.cycleOrder(players)
    if (!list.length) return false
    var next = MediaModel.cycle(list, activePlayer, delta)
    var nextKey = MediaModel.playerKey(next)
    var current = transferPlayback && playingPlayer ? playingPlayer : activePlayer
    var moving = transferPlayback && current && current.isPlaying && MediaModel.playerKey(current) !== nextKey

    preferredPlayerKey = nextKey
    // With the popup closed there is no pin: the next play, next or previous
    // key goes to this source instead.
    if (!next.isPlaying) lastPlayingKey = nextKey
    if (moving && (next.isPlaying || Actions.performAction(next, "play"))) Actions.performAction(current, "pause")

    osd.showSoon(strings.t("media.source"), "media-source", next)
    return true
  }

  readonly property MediaOsd osd: MediaOsd {
    shell: root.shell
    playersByKey: root.playersByKey
    fallbackPlayer: root.activePlayer
  }

  // ── IPC ─────────────────────────────────────────────────────────────────

  // Asks the bar widgets to add what they count with addWidgetMetrics(). A
  // signal argument would reach them as a copy, so they report back instead.
  signal metricsRequested()
  property var widgetMetrics: []

  function addWidgetMetrics(entry) {
    widgetMetrics.push(entry)
  }

  function statusJson() {
    var p = controlPlayer
    return JSON.stringify({
      hasPlayer: p !== null,
      hasMedia: MediaModel.hasShownTrack(p),
      playing: !!(p && p.isPlaying),
      identity: p ? p.identity || "" : "",
      desktopEntry: p ? p.desktopEntry || "" : "",
      title: p ? p.trackTitle || "" : "",
      artist: p ? p.trackArtist || "" : "",
      album: p ? p.trackAlbum || "" : "",
      artUrl: p ? p.trackArtUrl || "" : "",
      canGoNext: !!(p && p.canGoNext),
      canGoPrevious: !!(p && p.canGoPrevious),
      canTogglePlaying: !!(p && p.canTogglePlaying),
    })
  }

  function metricsJson() {
    widgetMetrics = []
    metricsRequested()
    return metrics.report({ players: players.length, playbackStreams: playbackStreams.length, coverStyle: preferences.coverStyle,
      shown: { key: display.shownKey, title: display.title, hasMedia: display.hasMedia }, widgets: widgetMetrics })
  }

  ShellIpc {
    target: "media"

    function status(): string { return root.statusJson() }
    function playPause(): string { return root.runAction("playPause", true, "") ? "ok" : "unhandled" }
    function next(): string { return root.runAction("next", true, "") ? "ok" : "unhandled" }
    function previous(): string { return root.runAction("previous", true, "") ? "ok" : "unhandled" }
    function play(): string { return root.runAction("play", true, "") ? "ok" : "unhandled" }
    function pause(): string { return root.runAction("pause", true, "") ? "ok" : "unhandled" }
    function sourceNext(): string { return root.switchSource(1, false) ? "ok" : "unhandled" }
    function sourcePrevious(): string { return root.switchSource(-1, false) ? "ok" : "unhandled" }
    function sourceSwitch(): string { return root.switchSource(1, true) ? "ok" : "unhandled" }
    function sourceSwitchPrevious(): string { return root.switchSource(-1, true) ? "ok" : "unhandled" }
    function ping(): string { return "ok" }
    // Development: docs/METRICS.md.
    function metrics(): string { return root.metricsJson() }
  }
}
