import QtQuick
import Quickshell.Services.Mpris
import "../lib/Display.js" as Display
import "../lib/MediaModel.js" as MediaModel
import "../lib/TrackHold.js" as TrackHold

// The track the bar and the popup show, held steady through what players do
// between tracks (lib/TrackHold.js), and its cover. A new local cover is
// compared with the player's app icon first (scripts/probe-art.sh): Chromium
// fills the gap between tracks with its icon as "art", and that is dropped so
// the previous cover stays until the real one arrives. Anything uncertain
// (no icon, a failed probe) is shown. Remote art is downloaded within limits
// by scripts/fetch-art.sh, only while a popup is open, and shown from the
// file: Qt itself never loads a cover from the network.
QtObject {
  id: display

  required property var player           // the active player
  required property var playersByKey
  required property var iconNames         // the player's icon names, for the probe
  required property string probeScript
  required property string fetchScript
  required property string artDir          // where downloaded covers go
  property bool fetchAllowed: false        // a popup is open
  property Metrics metrics: null

  // What is shown.
  property bool hasMedia: false
  property string title: ""
  property string artist: ""
  property string album: ""
  property string artUrl: ""          // the file shown: the player's, or a download of it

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
  property var verdicts: ({})         // probe key -> is art
  property int verdictCount: 0
  property string probing: ""         // probe key in flight
  property string fetching: ""        // remote cover in flight
  property string deferredArt: ""     // remote cover to fetch once a popup opens
  property string retryUrl: ""        // cover to load again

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
  onFetchAllowedChanged: if (fetchAllowed && deferredArt !== "" && deferredArt === liveArtUrl) fetch(deferredArt)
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
    if (action === "probe") probe(liveArtUrl)
    else if (action === "clear") clearArt()
    else if (action === "clearLater") artClear.restart()
  }

  function probe(url) {
    var source = Display.artSource(url)
    if (source === "remote") {
      fetch(url)
      return
    }
    if (source === "" || !iconNames.length) {
      accept(url, source !== "")   // only files and HTTP(S) are shown
      return
    }
    var path = Display.localPath(url)
    var key = TrackHold.probeKey(url, trackId)
    if (key in verdicts) {
      if (metrics) metrics.count("probeCacheHits")
      accept(url, verdicts[key])
    } else if (key !== probing) {
      probing = key
      runner.run({ url: url, key: key }, ["sh", probeScript, path].concat(iconNames))
    }
  }

  // While no popup is open nothing downloads: the old cover goes, and the
  // new one is fetched when one opens.
  function fetch(url) {
    if (!fetchAllowed) {
      deferredArt = url
      clearArt()
      return
    }
    deferredArt = ""
    if (url === fetching) return
    fetching = url
    fetcher.run({ url: url }, ["sh", fetchScript, url, artDir])
  }

  function remember(key, isArt) {
    if (verdictCount >= maxVerdicts) {
      verdicts = {}
      verdictCount = 0
    }
    verdicts[key] = isArt
    verdictCount++
  }

  // shown: the file to show for url, if not url itself.
  function accept(url, isArt, shown) {
    if (url !== liveArtUrl) return   // superseded while probing
    if (isArt) {
      artClear.stop()
      rejectedArtUrl = ""
      artUrl = shown || url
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

  // The view could not load the shown cover: retry, then give up on it for
  // this track rather than show the previous track's cover.
  function artFailed(url) {
    if (url !== artUrl) return
    var failures = (artFailures[url] || 0) + 1
    artFailures[url] = failures
    if (TrackHold.retryArt(failures)) {
      retryUrl = url
      artRetry.restart()
    } else {
      rejectedArtUrl = artOrigin
      artUrl = ""
      artOrigin = ""
    }
  }

  readonly property ScriptRunner runner: ScriptRunner {
    timeout: TrackHold.PROBE_TIMEOUT_MS
    metrics: display.metrics
    onFinished: function(tag, ok, output) {
      // A finished probe is final for this file on this track, even "cannot
      // tell" (no icon to compare with); a failed or hung one is not.
      var isArt = !(ok && TrackHold.isPlaceholder(output))
      if (ok) display.remember(tag.key, isArt)
      if (display.probing === tag.key) display.probing = ""
      display.accept(tag.url, isArt)
    }
  }

  readonly property ScriptRunner fetcher: ScriptRunner {
    timeout: TrackHold.FETCH_TIMEOUT_MS
    metrics: display.metrics
    onFinished: function(tag, ok, output) {
      if (display.fetching === tag.url) display.fetching = ""
      display.accept(tag.url, ok && output !== "", "file://" + encodeURI(output))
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
    onTriggered: if (display.retryUrl === display.artUrl && display.artOrigin === display.liveArtUrl) display.reloadArt(display.retryUrl)
  }
}
