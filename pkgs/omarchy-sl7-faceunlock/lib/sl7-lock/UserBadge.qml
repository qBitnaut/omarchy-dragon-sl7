import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons

// Round picture and name. The initial stands in until, and unless, the
// picture loads. Decoding is asynchronous, so a bad file never holds the lock.
Column {
  id: root

  property string name: ""
  property url picture: ""
  readonly property int diameter: 80

  spacing: 8

  Item {
    width: root.diameter
    height: root.diameter
    anchors.horizontalCenter: parent.horizontalCenter

    Rectangle {
      id: disc
      anchors.fill: parent
      radius: width / 2
      color: Commons.Color.lock.background
      layer.enabled: true
    }

    Text {
      textFormat: Text.PlainText
      anchors.centerIn: parent
      visible: photo.status !== Image.Ready
      text: root.name.trim().charAt(0).toUpperCase()
      color: Commons.Color.lock.text
      font.family: Style.font.family
      font.pixelSize: Math.round(root.diameter * 0.42)
    }

    Image {
      id: photo
      anchors.fill: parent
      source: root.picture
      asynchronous: true
      autoTransform: true
      fillMode: Image.PreserveAspectCrop
      sourceSize.width: root.diameter * 2
      sourceSize.height: root.diameter * 2
      visible: false
      layer.enabled: true
    }

    MultiEffect {
      anchors.fill: parent
      visible: photo.status === Image.Ready
      source: photo
      maskEnabled: true
      maskSource: disc
      maskThresholdMin: 0.5
      maskSpreadAtMin: 1.0
    }

    // Sets the disc apart where it matches what is behind it.
    Rectangle {
      anchors.fill: parent
      radius: width / 2
      color: "transparent"
      border.width: 2
      border.color: Commons.Color.lock.borderActive
    }
  }

  Text {
    textFormat: Text.PlainText
    anchors.horizontalCenter: parent.horizontalCenter
    width: Math.min(implicitWidth, 480)
    elide: Text.ElideRight
    text: root.name
    color: Commons.Color.lock.text
    font.family: Style.font.family
    font.pixelSize: Style.font.heading
  }
}
