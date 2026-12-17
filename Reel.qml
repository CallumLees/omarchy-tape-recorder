import QtQuick

// One reel: a flange showing how much tape it can hold, the tape wound on
// it so far, and a cassette hub (six teeth round the spindle hole) that
// turns. Flat shapes only; the hub turns as a transform, so nothing is
// redrawn while it spins.
Item {
  id: root

  property real flangeRadius: 40
  property real packRadius: 30
  property real hubRadius: 14
  property real tapeWidth: 2
  // Degrees, clockwise.
  property real angle: 0
  property color ink: "white"
  property color tape: "orange"
  property color pack: "brown"
  property color well: "black"

  width: flangeRadius * 2
  height: width

  // Flange.
  Rectangle {
    anchors.centerIn: parent
    width: root.flangeRadius * 2
    height: width
    radius: width / 2
    color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.04)
    border.width: 1
    border.color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.16)
    antialiasing: true
  }

  // The tape wound on: its outer turn is the same tape that runs to the
  // roller.
  Rectangle {
    anchors.centerIn: parent
    width: (root.packRadius - root.tapeWidth / 2) * 2
    height: width
    radius: width / 2
    color: root.pack
    antialiasing: true
  }

  // Hub.
  Item {
    anchors.centerIn: parent
    width: root.hubRadius * 2
    height: width
    rotation: root.angle

    Rectangle {
      anchors.fill: parent
      radius: width / 2
      color: root.ink
      antialiasing: true
    }
    Rectangle {
      id: hole
      anchors.centerIn: parent
      width: root.hubRadius * 1.16
      height: width
      radius: width / 2
      color: root.well
      antialiasing: true
    }
    Repeater {
      model: 6
      delegate: Rectangle {
        readonly property real reach: hole.width / 2 + 1
        width: root.hubRadius * 0.2
        height: root.hubRadius * 0.3 + 1
        x: root.hubRadius - width / 2
        y: root.hubRadius - reach
        radius: width * 0.25
        color: root.ink
        antialiasing: true
        transform: Rotation { origin.x: width / 2; origin.y: reach; angle: index * 60 }
      }
    }
  }
}
