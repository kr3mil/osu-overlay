import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Ui

// osu! overlay driven by tosu (http://127.0.0.1:24050), drawn on the Wayland
// overlay layer so it shows above a fullscreen game.
//
//   * BTMC-style map card, top middle, with the difficulty graph and a
//     progress marker. Visible whenever osu is running; set showDuringPlay to
//     false to hide it while playing.
//   * PP list (100% .. 95%): visible at song select only.
//
// With showDuringPlay false nothing is on screen while playing: the overlay
// windows are not even mapped (visible: false), so the compositor has only the
// game to draw and can keep its tearing / direct-scanout path. With it true the
// card is drawn over the game during play, which may cost some of that.
//
// Only talks to tosu on 127.0.0.1, and every value is shown as plain text.
Item {
  id: root

  readonly property string endpoint: "http://127.0.0.1:24050/json/v2"
  readonly property var accuracies: [100, 99, 98, 97, 96, 95]

  // Switch: show the map card (with graph) while playing? See osu-overlay-play.
  property bool showDuringPlay: true

  // ---- state from tosu -----------------------------------------------------
  property bool connected: false
  property string stateName: ""
  property string artist: ""
  property string title: ""
  property string version: ""
  property real stars: 0
  property real bpm: 0
  property real cs: 0
  property real ar: 0
  property real od: 0
  property real hp: 0
  property string mods: ""
  property var pp: ({})
  property real ppNow: 0
  property real ppFc: 0
  property int h100: 0
  property int h50: 0
  property int h0: 0
  property int sbreaks: 0
  property string bgUrl: ""
  property var markers: []
  property real mapSeconds: 0
  property var graphData: []
  property string graphSig: ""
  property real progress: 0

  // ---- when to show --------------------------------------------------------
  readonly property bool playing: stateName === "play"
  // True once a play frame has been seen and until we leave play/result screen.
  // The result screen keeps showing the last play frame (hits, pp, graph) instead of the SS pp.
  property bool havePlay: false
  readonly property bool showPlayLayout: playing || (stateName === "resultScreen" && havePlay)
  // tosu names song select "selectPlay" on stable; match any "select" so lazer's name works too.
  readonly property bool atSongSelect: /select/i.test(stateName)
  readonly property bool showCard: connected && (showDuringPlay || !playing)
  readonly property bool showPp: connected && atSongSelect

  onStateNameChanged: console.log("osu-overlay: state is now '" + stateName + "'")

  property color background: Color.menu.background
  property color foreground: Color.menu.text
  property color border: Color.menu.border
  property var borderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(2)))
  property string fontFamily: Style.font.menuFamily

  // ---- polling -------------------------------------------------------------
  property bool busy: false

  function num(value) {
    var n = Number(value)
    return isFinite(n) ? n : 0
  }

  function text(value, max) {
    return String(value === undefined || value === null ? "" : value).slice(0, max || 200)
  }

  function apply(d) {
    if (!d || !d.state || !d.beatmap || !d.beatmap.stats) {
      connected = false
      return
    }
    var b = d.beatmap
    var s = b.stats
    stateName = text(d.state.name, 40)
    var inResult = stateName === "resultScreen"
    if (stateName === "play") havePlay = true
    else if (!inResult) havePlay = false
    var frozen = inResult && havePlay   // keep the last play frame on the result screen
    artist = text(b.artist)
    title = text(b.title)
    version = text(b.version)
    stars = num(s.stars && s.stars.total)
    bpm = num(s.bpm && s.bpm.realtime)
    cs = num(s.cs && s.cs.converted)
    ar = num(s.ar && s.ar.converted)
    od = num(s.od && s.od.converted)
    hp = num(s.hp && s.hp.converted)

    var list = d.play && d.play.mods && Array.isArray(d.play.mods.array) ? d.play.mods.array : []
    var names = []
    for (var i = 0; i < list.length && i < 12; i++) {
      var a = list[i] && list[i].acronym
      if (a && a !== "NM") names.push(text(a, 4))
    }
    mods = names.join(" ")

    var acc = d.performance && d.performance.accuracy ? d.performance.accuracy : {}
    var table = {}
    for (var j = 0; j < accuracies.length; j++)
      table[accuracies[j]] = num(acc[String(accuracies[j])])
    pp = table

    var live = d.play && d.play.pp ? d.play.pp : {}
    if (!frozen) {
      ppNow = num(live.current)
      ppFc = num(live.fc)
    }
    var hits = d.play && d.play.hits ? d.play.hits : {}
    var n100 = Math.round(num(hits["100"]))
    var n50 = Math.round(num(hits["50"]))
    var n0 = Math.round(num(hits["0"]))
    var nsb = Math.round(num(hits["sliderBreaks"]))
    var t0 = b.time || {}
    var prog = num(t0.mp3Length) > 0 ? Math.max(0, Math.min(1, num(t0.live) / num(t0.mp3Length))) : 0
    var inPlay = stateName === "play"
    if (inPlay) {
      if (n100 + n50 + n0 === 0) {
        if (markers.length) markers = []
      } else {
        var added = []
        var sb = nsb > sbreaks
        if (n100 > h100) added.push({ kind: "100", pos: prog, sb: sb })
        if (n50 > h50) added.push({ kind: "50", pos: prog, sb: sb })
        if (n0 > h0) added.push({ kind: "x", pos: prog, sb: false })
        if (added.length) markers = markers.concat(added).slice(-400)
      }
    } else if (stateName !== "resultScreen" && markers.length) {
      markers = []
    }
    if (!frozen) {
      h100 = n100
      h50 = n50
      h0 = n0
      sbreaks = nsb
    }

    var bgPath = d.directPath && d.directPath.beatmapBackground ? String(d.directPath.beatmapBackground) : ""
    var songs = d.folders && d.folders.songs ? String(d.folders.songs) : ""
    var rel = ""
    if (bgPath && bgPath !== ".") {
      rel = (songs && bgPath.indexOf(songs) === 0) ? bgPath.slice(songs.length) : bgPath
      rel = rel.replace(/^[\\\/]+/, "").replace(/\\/g, "/")
    }
    var url = rel ? "http://127.0.0.1:24050/files/beatmap/" + encodeURI(rel) : ""
    if (url !== bgUrl) bgUrl = url

    var t = b.time || {}
    mapSeconds = num(t.mp3Length) / 1000
    if (!frozen)
      progress = num(t.mp3Length) > 0 ? Math.max(0, Math.min(1, num(t.live) / num(t.mp3Length))) : 0

    updateGraph(d.performance && d.performance.graph)
    connected = true
  }

  // Sum the difficulty channels like BTMC does, smooth them, and keep at most
  // 600 points. Only redone when the graph actually changes.
  readonly property var graphChannels: ["aim", "aimNoSliders", "reading", "flashlight", "speed", "strains", "movement", "color", "rhythm", "stamina"]

  function updateGraph(g) {
    if (!g || !Array.isArray(g.xaxis) || !Array.isArray(g.series) || g.xaxis.length < 2) {
      if (graphData.length) { graphData = []; graphSig = "" }
      return
    }
    var n = g.xaxis.length
    var sig = n + ":" + g.series.length + ":" + g.xaxis[n - 1]
    for (var k = 0; k < g.series.length && k < 12; k++) {
      var sd = g.series[k] && g.series[k].data
      if (Array.isArray(sd)) {
        var acc = 0
        for (var m = 0; m < sd.length; m += Math.max(1, Math.floor(sd.length / 12))) acc += num(sd[m])
        sig += ":" + Math.round(acc * 100)
      }
    }
    if (sig === graphSig) return
    graphSig = sig

    var sum = []
    for (var i = 0; i < n; i++) sum.push(0)
    for (var si = 0; si < g.series.length && si < 12; si++) {
      var ser = g.series[si]
      if (!ser || graphChannels.indexOf(ser.name) < 0 || !Array.isArray(ser.data)) continue
      for (var j = 0; j < n && j < ser.data.length; j++) sum[j] += num(ser.data[j])
    }

    var stride = Math.max(1, Math.ceil(n / 600))
    var pts = []
    for (var q = 0; q < n; q += stride) pts.push(sum[q])
    var radius = Math.max(0, Math.round(pts.length / 300))
    var out = []
    for (var a = 0; a < pts.length; a++) {
      var total = 0, count = 0
      for (var w = Math.max(0, a - radius); w <= Math.min(pts.length - 1, a + radius); w++) { total += pts[w]; count++ }
      out.push(total / count)
    }
    graphData = out
  }

  function poll() {
    if (busy) return
    busy = true
    var xhr = new XMLHttpRequest()
    xhr.timeout = 1500
    xhr.onreadystatechange = function() {
      if (xhr.readyState !== XMLHttpRequest.DONE) return
      busy = false
      if (xhr.status !== 200 || xhr.responseText.length > 3000000) {
        connected = false
        return
      }
      try {
        apply(JSON.parse(xhr.responseText))
      } catch (e) {
        console.log("osu-overlay: error: " + e)
        connected = false
      }
    }
    xhr.open("GET", endpoint)
    xhr.send()
  }

  // Fast while osu is running, slow while waiting for it.
  Timer {
    interval: root.connected ? (root.playing ? 150 : 250) : 2000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: root.poll()
  }

  component Stat: Column {
    property string label
    property string value
    spacing: 0
    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      textFormat: Text.PlainText
      text: parent.value
      color: root.foreground
      font.family: "monospace"
      font.pixelSize: Style.space(15)
      font.bold: false
    }
    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      textFormat: Text.PlainText
      text: parent.label
      color: root.foreground
      opacity: 0.55
      font.family: "monospace"
      font.pixelSize: Style.space(8)
    }
  }

  function one(v) { return (Math.round(v * 10) / 10).toString() }

  // ---- map card, top middle: BTMC look and size ------------------------------
  readonly property color hundredColor: "#6EF063"
  readonly property color fiftyColor: "#F0E263"
  readonly property color missColor: "#F06363"
  readonly property color outlineColor: "#F3F589"
  readonly property color dashColor: "#254982"
  readonly property string fontDir: Qt.resolvedUrl("fonts/")

  FontLoader { id: balooBold; source: root.fontDir + "Baloo2-Bold.ttf" }
  FontLoader { id: balooMedium; source: root.fontDir + "Baloo2-Medium.ttf" }
  readonly property string boldFont: balooBold.status === FontLoader.Ready ? balooBold.name : "sans-serif"
  readonly property string mediumFont: balooMedium.status === FontLoader.Ready ? balooMedium.name : "sans-serif"

  // osu!'s star rating colour spectrum, as BTMC uses it.
  function diffColor(r) {
    if (r < 0.1) return "#AAAAAA"
    if (r >= 9) return "#000000"
    var st = [[0.1, "#AAAAAA"], [1.25, "#4290FB"], [2, "#4FC0FF"], [2.5, "#4FFFD5"], [3.3, "#7CFF4F"],
              [4.2, "#F6F05C"], [5, "#FF8068"], [6.7, "#FF4E6F"], [7.7, "#C645B8"], [9, "#6563DE"]]
    for (var i = 1; i < st.length; i++) {
      if (r <= st[i][0]) {
        var f = (r - st[i - 1][0]) / (st[i][0] - st[i - 1][0])
        var c0 = Qt.color(st[i - 1][1]), c1 = Qt.color(st[i][1])
        return Qt.rgba(c0.r + (c1.r - c0.r) * f, c0.g + (c1.g - c0.g) * f, c0.b + (c1.b - c0.b) * f, 1)
      }
    }
    return "#6563DE"
  }

  component BT: Text {
    textFormat: Text.PlainText
    color: "white"
    font.family: root.boldFont
    font.weight: Font.Bold
  }

  // Calibration: pixels added to each text's y so the glyphs land where BTMC has them.
  readonly property real cTitle: -9
  readonly property real cDiff: -7
  readonly property real cStatL: 0
  readonly property real cStatV: 0
  readonly property real cHit: -4
  readonly property real cPp: 1.5

  PanelWindow {
    id: cardWindow
    visible: root.showCard || card.opacity > 0
    anchors { top: true }
    margins { top: 0 }
    implicitWidth: Style.space(570)
    implicitHeight: Style.space(87) + Style.space(64)
    color: "transparent"
    mask: Region {}
    WlrLayershell.namespace: "osu-overlay-card"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    Item {
      id: card
      anchors { left: parent.left; right: parent.right; top: parent.top }
      height: Style.space(87)
      clip: true
      opacity: root.showCard ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }

      readonly property real bw: Style.space(5)
      readonly property real inner: width - 2 * bw
      readonly property real leftW: inner * 0.6
      readonly property real rightW: inner * 0.4
      readonly property real contentH: height - bw            // 82, as BTMC's inner height
      readonly property real frameH: height + Style.space(20)

      // Gradient body (drawn taller so the top corners are clipped off).
      Rectangle {
        x: 0; y: -Style.space(20)
        width: parent.width; height: card.frameH
        radius: Style.space(15)
        gradient: Gradient {
          GradientStop { position: 0; color: "#1D3860" }
          GradientStop { position: 1; color: "#072045" }
        }
      }

      // Left: beatmap background, title, difficulty, star rating, stats.
      Item {
        id: leftPanel
        x: card.bw; y: 0
        width: card.leftW; height: card.contentH
        clip: true

        Image {
          id: bgImage
          visible: status === Image.Ready
          source: root.bgUrl
          asynchronous: true
          cache: true
          fillMode: Image.PreserveAspectCrop
          width: parent.width; height: parent.height
        }
        Rectangle { anchors.fill: parent; color: "#000000"; opacity: bgImage.visible ? 0.6 : 0 }

        BT {
          x: Style.space(5); y: Style.space(5) + root.cTitle
          width: parent.width - Style.space(10)
          text: root.artist + " - " + root.title
          elide: Text.ElideRight
          font.pixelSize: Style.space(19)
        }
        BT {
          x: Style.space(5); y: Style.space(24) + root.cDiff
          width: parent.width - Style.space(10)
          text: root.version + (root.mods ? "  +" + root.mods : "")
          elide: Text.ElideRight
          color: "#c2c2c2"
          font.family: root.mediumFont
          font.weight: Font.Medium
          font.pixelSize: Style.space(15)
        }

        Rectangle {
          id: starPill
          x: Style.space(5)
          y: parent.height - height - Style.space(5)
          width: Style.space(81)
          height: Style.space(26)
          radius: Style.space(5)
          color: root.diffColor(root.stars)
          Behavior on color { ColorAnimation { duration: Style.duration(300) } }

          readonly property real gap: (width - Style.space(10) - starNum.implicitWidth - Style.space(16)) / 3
          BT {
            id: starNum
            x: Style.space(5) + starPill.gap
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: Style.space(1)
            text: (Math.round(root.stars * 100) / 100).toString()
            color: "#FFDD55"
            font.pixelSize: Style.space(17)
          }
          Item {
            x: Style.space(5) + starPill.gap * 2 + starNum.implicitWidth
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(16); height: Style.space(16)
            Canvas {
              anchors.fill: parent
              onPaint: {
                var c = getContext("2d"); c.reset()
                var cx = width / 2, cy = height / 2 + height * 0.04, R = width / 2, r = R * 0.4
                c.beginPath()
                for (var i = 0; i < 10; i++) {
                  var rad = i % 2 === 0 ? R : r
                  var a = -Math.PI / 2 + i * Math.PI / 5
                  c.lineTo(cx + rad * Math.cos(a), cy + rad * Math.sin(a))
                }
                c.closePath(); c.fillStyle = "#FFDD55"; c.fill()
              }
            }
          }
        }

        Repeater {
          model: [
            { label: "BPM", value: Math.round(root.bpm).toString() },
            { label: "CS", value: root.one(root.cs) },
            { label: "AR", value: root.one(root.ar) },
            { label: "OD", value: root.one(root.od) },
            { label: "HP", value: root.one(root.hp) }
          ]
          delegate: Item {
            required property var modelData
            required property int index
            readonly property real colW: Style.space(32)
            x: leftPanel.width + Style.space(0.5) - (5 - index) * colW
            width: colW; height: leftPanel.height
            BT {
              anchors.horizontalCenter: parent.horizontalCenter
              y: Style.space(51) + root.cStatL
              text: modelData.label
              font.pixelSize: Style.space(14)
            }
            BT {
              anchors.horizontalCenter: parent.horizontalCenter
              y: Style.space(63) + root.cStatV
              text: modelData.value
              font.pixelSize: Style.space(14)
            }
          }
        }
      }

      // Right: hit counts and pp, split by dashed lines.
      Item {
        id: rightPanel
        x: card.bw + card.leftW; y: 0
        width: card.rightW; height: card.contentH
        readonly property real splitY: Style.space(48)

        Canvas {
          anchors.fill: parent
          property bool playing: root.showPlayLayout
          onPlayingChanged: requestPaint()
          onWidthChanged: requestPaint()
          onHeightChanged: requestPaint()
          onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            ctx.strokeStyle = root.dashColor
            ctx.lineWidth = 3
            ctx.setLineDash([6, 4])
            ctx.beginPath()
            ctx.moveTo(1.5, 0)
            ctx.lineTo(1.5, height)
            if (playing) {
              ctx.moveTo(0, parent.splitY)
              ctx.lineTo(width, parent.splitY)
            }
            ctx.stroke()
          }
        }

        Item {
          anchors { left: parent.left; right: parent.right; top: parent.top }
          height: rightPanel.splitY
          opacity: root.showPlayLayout ? 1 : 0
          Behavior on opacity { NumberAnimation { duration: Style.duration(250) } }
          Repeater {
            model: [
              { tint: root.hundredColor, count: root.h100 },
              { tint: root.fiftyColor, count: root.h50 },
              { tint: root.missColor, count: root.h0 }
            ]
            delegate: Item {
              required property var modelData
              required property int index
              readonly property real itemW: Style.space(32)
              readonly property real gap: (rightPanel.width - itemW * 3) / 4
              x: gap + index * (itemW + gap)
              width: itemW; height: parent.height
              BT {
                anchors.horizontalCenter: parent.horizontalCenter
                y: Style.space(5) + root.cHit
                text: modelData.count.toString()
                font.pixelSize: Style.space(22)
              }
              Rectangle {
                y: Style.space(30)
                width: parent.width; height: Style.space(7); radius: Style.space(4)
                color: modelData.tint
              }
            }
          }
        }

        Item {
          id: ppRow
          anchors { left: parent.left; right: parent.right }
          y: root.showPlayLayout ? rightPanel.splitY : 0
          height: root.showPlayLayout ? parent.height - rightPanel.splitY : parent.height
          Behavior on y { NumberAnimation { duration: Style.duration(300); easing.type: Easing.OutCubic } }
          Behavior on height { NumberAnimation { duration: Style.duration(300); easing.type: Easing.OutCubic } }

          BT {
            x: parent.width * 0.25 - width / 2
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: root.cPp
            opacity: root.showPlayLayout ? 1 : 0
            text: Math.round(root.ppNow) + "pp"
            font.pixelSize: Style.space(17)
          }
          BT {
            x: parent.width * 0.5 - width / 2
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: root.cPp
            opacity: root.showPlayLayout ? 1 : 0
            text: "/"
            font.pixelSize: Style.space(17)
          }
          BT {
            x: (root.showPlayLayout ? parent.width * 0.75 : parent.width * 0.5) - width / 2
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: root.cPp
            scale: root.showPlayLayout ? 1 : 1.5
            Behavior on x { NumberAnimation { duration: Style.duration(300); easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: Style.duration(300); easing.type: Easing.OutCubic } }
            text: Math.round(root.showPlayLayout ? root.ppFc : (root.pp[100] || 0)) + "pp"
            font.pixelSize: Style.space(17)
          }
        }
      }

      // Yellow frame on top of the content, so the inner corners come out rounded like BTMC.
      Rectangle {
        x: 0; y: -Style.space(20)
        width: parent.width; height: card.frameH
        radius: Style.space(15)
        color: "transparent"
        border.width: card.bw
        border.color: root.outlineColor
      }
    }

    // Difficulty graph under the card: hangs from the top, hit markers on top of it.
    Canvas {
      id: graph
      x: Style.space(10)
      y: card.height
      width: Style.space(549)
      height: Style.space(64)
      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        var d = root.graphData
        var n = d.length
        if (n >= 2) {
          var max = 0
          for (var i = 0; i < n; i++) max = Math.max(max, d[i])
          if (max > 0) {
            var path = function() {
              ctx.beginPath()
              ctx.moveTo(0, 0)
              for (var k = 0; k < n; k++) ctx.lineTo(k / (n - 1) * width, d[k] / max * (height - 2))
              ctx.lineTo(width, 0)
              ctx.closePath()
            }
            var g = ctx.createLinearGradient(0, 0, 0, height)
            g.addColorStop(0, "rgba(185, 234, 255, 0.3)")
            g.addColorStop(1, "rgba(185, 234, 255, 0)")
            path()
            ctx.fillStyle = g
            ctx.fill()
            var px = root.progress * width
            ctx.save()
            ctx.beginPath()
            ctx.rect(0, 0, px, height)
            ctx.clip()
            path()
            ctx.fillStyle = "rgba(185, 234, 255, 0.7)"
            ctx.fill()
            ctx.restore()
          }
        }
        // Hit markers: 100s and 50s short, slider breaks and misses tall.
        var mk = root.markers
        for (var m = 0; m < mk.length; m++) {
          var kind = mk[m].kind
          var h = (kind === "x" || mk[m].sb) ? 24 : 12
          ctx.fillStyle = kind === "x" ? root.missColor : (kind === "50" ? root.fiftyColor : root.hundredColor)
          var x = mk[m].pos * width - 2
          ctx.beginPath()
          ctx.moveTo(x + 2, 4)
          ctx.arcTo(x + 4, 4, x + 4, 4 + h, 2)
          ctx.arcTo(x + 4, 4 + h, x, 4 + h, 2)
          ctx.arcTo(x, 4 + h, x, 4, 2)
          ctx.arcTo(x, 4, x + 4, 4, 2)
          ctx.closePath()
          ctx.fill()
        }
      }
      Connections {
        target: root
        function onGraphDataChanged() { graph.requestPaint() }
        function onProgressChanged() { graph.requestPaint() }
        function onMarkersChanged() { graph.requestPaint() }
      }
    }
  }

  // ---- PP list, song select only -------------------------------------------
  PanelWindow {
    id: ppWindow
    visible: root.showPp || ppCard.opacity > 0
    // Horizontally centred, a little below the middle of the screen: sits in the
    // gap between the leaderboard (left) and the song list (right).
    anchors { top: true }
    margins { top: Math.max(0, Math.round((ppWindow.screen ? ppWindow.screen.height : 1440) / 2 - ppWindow.implicitHeight / 2 + Style.space(90))) }
    implicitWidth: Style.space(210)
    implicitHeight: Style.space(16) + root.accuracies.length * Style.space(36) + Style.space(28)
    color: "transparent"
    mask: Region {}
    WlrLayershell.namespace: "osu-overlay-pp"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    BorderSurface {
      id: ppCard
      anchors.fill: parent
      radius: Style.cornerRadius
      color: root.background
      borderSpec: root.borderSpec
      opacity: root.showPp ? 0.92 : 0
      Behavior on opacity { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }

      Column {
        anchors.fill: parent
        anchors.margins: Style.space(10)
        spacing: Style.space(2)

        Text {
          textFormat: Text.PlainText
          text: "PP" + (root.mods ? "  +" + root.mods : "")
          color: root.foreground
          opacity: 0.7
          font.family: root.fontFamily
          font.pixelSize: Style.space(13)
          font.bold: true
        }

        Repeater {
          model: root.accuracies
          delegate: Item {
            required property int modelData
            required property int index
            width: parent.width
            height: Style.space(34)
            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: modelData + "%"
              color: root.foreground
              opacity: 0.75
              font.family: root.fontFamily
              font.pixelSize: Style.space(index === 0 ? 17 : 14)
            }
            Text {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: Math.round(root.pp[modelData] || 0) + "pp"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.space(index === 0 ? 24 : 19)
              font.bold: true
            }
          }
        }
      }
    }
  }
}
