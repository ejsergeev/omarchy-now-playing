import QtQuick
import Quickshell.Services.Mpris
import "../lib/Display.js" as Display
import "../lib/MediaModel.js" as MediaModel
import "../lib/TrackHold.js" as TrackHold

// The track the bar and the popup show, held steady through what players do
// between tracks (lib/TrackHold.js), and its cover. Every new cover goes
// through scripts/prepare-art.sh first, which makes a small PNG of it within
// limits (downloading it, for a web address, only while a popup is open);
// Qt only ever shows that copy. A local cover is also compared with the
// player's app icon: Chromium fills the gap between tracks with its icon as
// "art", and that is dropped so the previous cover stays until the real one
// arrives.
QtObject {
  id: display

  required property var player           // the active player
  required property var playersByKey
  required property var iconNames         // the player's icon names, for the probe
  required property string prepareScript
  required property string artDir          // where prepared covers go
  property bool fetchAllowed: false        // a popup is open
  property Metrics metrics: null

  // What is shown.
  property bool hasMedia: false
  property string title: ""
  property string artist: ""
  property string album: ""
  property string artUrl: ""          // the prepared copy shown

  // The shown cover failed to load and is worth another try.
  signal reloadArt(string url)

  // The last skip sent from here: { key, at } (Service.lastSkip).
  property var lastSkip: null

  // Set just before the user picks a player: it shows without a hold.
  property bool explicit: false

  property string shownKey: ""        // player whose metadata is shown
  property string artPlayerKey: ""    // player the shown cover came from
  property string artOrigin: ""       // the player's URL for the shown cover
  property string trackId: ""
  property string rejectedArtUrl: ""  // a placeholder served instead of art
  property var artFailures: ({})      // url -> failed loads, this track
  property var verdicts: ({})         // probe key -> { isArt, file }
  property int verdictCount: 0
  property string preparing: ""       // probe key in flight
  property string deferredArt: ""     // remote cover to prepare once a popup opens
  property string retryUrl: ""        // cover to prepare again

  readonly property int maxVerdicts: 256
  readonly property string playerKey: MediaModel.playerKey(player)
  readonly property bool liveMedia: MediaModel.hasShownTrack(player)
  readonly property string liveArtUrl: player && player.trackArtUrl ? String(player.trackArtUrl) : ""
  readonly property string signature: MediaModel.trackSignature(player)

  // Players update their metadata one property at a time, and selection
  // follows; deciding at the end of the turn sees the whole change, not a
  // half-updated track that would apply as a blank.
  onSignatureChanged: Qt.callLater(refresh)
  onPlayerChanged: Qt.callLater(refresh)
  onPlayersByKeyChanged: Qt.callLater(refresh)
  onFetchAllowedChanged: if (fetchAllowed && deferredArt !== "" && deferredArt === liveArtUrl) prepare(deferredArt, false)
  Component.onCompleted: apply()

  function refresh() {
    var action = TrackHold.refreshAction({
      hasPlayer: !!player, key: playerKey, shownKey: shownKey,
      shownGone: shownKey !== "" && !playersByKey[shownKey],
      explicit: explicit, liveMedia: liveMedia,
    })
    if (action === "waitSwitch") {
      blankHold.stop()
      switchHold.restart()
      return
    }
    explicit = false
    switchHold.stop()
    shownKey = playerKey
    if (action === "apply") {
      blankHold.stop()
      apply()
    } else {
      blankHold.interval = TrackHold.blankHoldMs(player.playbackState === MprisPlaybackState.Stopped,
        TrackHold.sinceSkip(lastSkip, playerKey, Date.now()))
      blankHold.restart()
    }
  }

  function apply() {
    var id = TrackHold.trackIdentity(playerKey, player)
    if (id !== trackId) {
      trackId = id
      rejectedArtUrl = ""
      artFailures = {}
    }
    // Another app's cover never stays on this app's track.
    if (artUrl !== "" && playerKey !== artPlayerKey) clearArt()
    title = player ? player.trackTitle || "" : ""
    artist = player ? player.trackArtist || "" : ""
    album = player ? player.trackAlbum || "" : ""
    hasMedia = liveMedia

    var action = TrackHold.artAction({ liveArtUrl: liveArtUrl, artUrl: artOrigin, rejectedArtUrl: rejectedArtUrl, liveMedia: liveMedia })
    if (action === "probe") prepare(liveArtUrl, false)
    else if (action === "clear") clearArt()
    else if (action === "clearLater") artClear.restart()
  }

  // retry: the cover failed before; prepare it again rather than trust the
  // copy already made.
  function prepare(url, retry) {
    var source = Display.artSource(url)
    if (source === "") {
      accept(url, false, "")   // only files and HTTP(S) are shown
      return
    }
    var key = TrackHold.probeKey(url, trackId)
    if (!retry && key in verdicts) {
      if (metrics) metrics.count("probeCacheHits")
      accept(url, verdicts[key].isArt, verdicts[key].file)
      return
    }
    // While no popup is open nothing downloads: the old cover goes, and the
    // new one is fetched when one opens.
    if (source === "remote" && !fetchAllowed) {
      deferredArt = url
      clearArt()
      return
    }
    deferredArt = ""
    if (key === preparing) return
    preparing = key
    var input = source === "remote" ? ["url", url] : ["file", Display.localPath(url)].concat(iconNames)
    runner.run({ url: url, key: key, retry: retry }, ["sh", prepareScript, artDir].concat(input))
  }

  function remember(key, verdict) {
    if (verdictCount >= maxVerdicts) {
      verdicts = {}
      verdictCount = 0
    }
    verdicts[key] = verdict
    verdictCount++
  }

  // file: the prepared copy of url.
  function accept(url, isArt, file) {
    if (url !== liveArtUrl) return   // superseded while preparing
    if (isArt) {
      artClear.stop()
      rejectedArtUrl = ""
      artUrl = file
      artOrigin = url
      artPlayerKey = playerKey
    } else {
      rejectedArtUrl = url
      artClear.restart()
    }
  }

  function clearArt() {
    artClear.stop()
    artUrl = ""
    artOrigin = ""
  }

  // The view could not load the shown cover.
  function artFailed(url) {
    if (url === artUrl) failed(artOrigin)
  }

  // The cover could not be prepared or shown: prepare it again, then give
  // up on it for this track rather than show the previous track's cover.
  // Browsers announce an art file before it is fully written.
  function failed(url) {
    if (url !== liveArtUrl) return
    var failures = (artFailures[url] || 0) + 1
    artFailures[url] = failures
    if (TrackHold.retryArt(failures)) {
      retryUrl = url
      artRetry.restart()
      return
    }
    rejectedArtUrl = url
    if (artOrigin === url) clearArt()
    else artClear.restart()
  }

  readonly property ScriptRunner runner: ScriptRunner {
    timeout: TrackHold.PREPARE_TIMEOUT_MS
    metrics: display.metrics
    onFinished: function(tag, ok, output) {
      if (display.preparing === tag.key) display.preparing = ""
      var lines = ok ? output.split("\n") : []
      if (!lines.length || lines[0] === "") {
        display.failed(tag.url)
        return
      }
      // A prepared cover is final for this file on this track, the icon
      // check included ("cannot tell" shows it).
      var file = "file://" + encodeURI(lines[0])
      var verdict = { isArt: !TrackHold.isPlaceholder(lines[1] || ""), file: file }
      display.remember(tag.key, verdict)
      var reload = tag.retry && file === display.artUrl
      display.accept(tag.url, verdict.isArt, file)
      if (reload && file === display.artUrl) display.reloadArt(file)
    }
  }

  readonly property Timer switchHold: Timer {
    interval: TrackHold.SWITCH_HOLD_MS
    onTriggered: {
      display.shownKey = display.playerKey
      display.blankHold.stop()
      display.apply()
    }
  }

  readonly property Timer blankHold: Timer {
    interval: TrackHold.BLANK_HOLD_MS
    onTriggered: display.apply()
  }

  readonly property Timer artClear: Timer {
    interval: TrackHold.ART_CLEAR_MS
    onTriggered: if (display.liveArtUrl === "" || display.liveArtUrl === display.rejectedArtUrl) display.clearArt()
  }

  readonly property Timer artRetry: Timer {
    interval: TrackHold.ART_RETRY_MS
    onTriggered: if (display.retryUrl === display.liveArtUrl) display.prepare(display.retryUrl, true)
  }
}
