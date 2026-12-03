import QtQuick
import qs.Commons
import "../lib/Glyphs.js" as Glyphs

// The popup's head, as in the audio panel: the shown source's state, the
// title and a playful status. Which app plays each source is told in the
// source list, shown when there are several.
Item {
  id: hero

  required property Theme theme
  required property bool playing
  required property string title
  required property string status

  implicitHeight: Math.max(glyph.implicitHeight, labels.implicitHeight)

  Label {
    id: glyph
    theme: hero.theme
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    text: hero.playing ? Glyphs.PLAY : Glyphs.PAUSE
    font.pixelSize: hero.theme.display
    elide: Text.ElideNone
  }

  Column {
    id: labels
    anchors.left: glyph.right
    anchors.leftMargin: Style.space(14)
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(2)

    Label {
      theme: hero.theme
      width: parent.width
      text: hero.title
      font.pixelSize: hero.theme.title
      font.bold: true
    }

    Label {
      theme: hero.theme
      width: parent.width
      dim: 1.4
      text: hero.status.toUpperCase()
      font.pixelSize: hero.theme.caption
      font.bold: true
      font.letterSpacing: 1.2
    }
  }
}
