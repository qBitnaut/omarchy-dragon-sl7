import QtQuick
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons

// Battery level for the lock screen. Loaded on request only; hidden on a
// machine without a battery.
Text {
  id: root

  readonly property var device: UPower.displayDevice
  readonly property bool present: !!(device && device.isPresent)
  readonly property real fraction: present ? Math.max(0, Math.min(1, device.percentage)) : 0
  readonly property var icons: ["\u{f007a}", "\u{f007b}", "\u{f007c}", "\u{f007d}", "\u{f007e}", "\u{f007f}", "\u{f0080}", "\u{f0081}", "\u{f0082}", "\u{f0079}"]

  objectName: "lockBattery"
  textFormat: Text.PlainText
  visible: present
  text: !present ? ""
    : (device.state === UPowerDeviceState.Charging ? "\u{f0084}" : icons[Math.min(9, Math.floor(fraction * 10))])
      + " " + Math.round(fraction * 100) + "%"
  color: Commons.Color.lock.text
  font.family: Style.font.family
  font.pixelSize: Style.font.heading
}
