import QtQuick
import Quickshell
import Quickshell.Wayland

// Stills of each screen for the lock background, taken before the session lock
// engages (as shell/restart-cover.qml holds one over a restart). They live in
// memory only and are never written to disk. The lock never waits on this: the
// capture gives up after timeoutMs, and the caller ends it when it locks. It is
// loaded on its own, so a failure to load leaves the lock on the wallpaper.
Item {
  id: root

  // Screen name -> ItemGrabResult. Holding the result keeps its image alive.
  property var stills: ({})
  property bool capturing: false
  readonly property int timeoutMs: 350
  // A twelfth of the screen: unreadable even without the blur drawn over it.
  readonly property int downscale: 12

  signal finished()

  function start() {
    clear()
    capturing = true
    deadline.restart()
  }

  // Ends the capture and takes its windows down; stills already taken stay.
  function stop() {
    if (!capturing) return
    capturing = false
    deadline.stop()
    finished()
  }

  function clear() {
    capturing = false
    deadline.stop()
    stills = ({})
  }

  function urlFor(screen) {
    var result = screen ? stills[screen.name] : null
    return result ? result.url : ""
  }

  function store(name, result) {
    if (!capturing || !name) return

    var next = ({})
    for (var key in stills) next[key] = stills[key]
    next[name] = result
    stills = next
    if (Object.keys(next).length >= Quickshell.screens.length) stop()
  }

  Timer {
    id: deadline
    interval: root.timeoutMs
    onTriggered: root.stop()
  }

  Variants {
    model: root.capturing ? Quickshell.screens : []

    PanelWindow {
      id: window
      required property var modelData

      screen: modelData
      color: "transparent"
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      mask: Region {}
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      WlrLayershell.namespace: "omarchy-lock-backdrop"

      ScreencopyView {
        anchors.fill: parent
        captureSource: window.modelData
        paintCursor: false
        onHasContentChanged: {
          if (!hasContent) return
          var name = window.modelData.name
          grabToImage(function(result) { root.store(name, result) },
            Qt.size(Math.max(1, Math.round(width / root.downscale)), Math.max(1, Math.round(height / root.downscale))))
        }
      }
    }
  }
}
