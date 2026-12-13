// Lock Screen Settings: a window of its own, in its own quickshell process,
// that only edits ~/.config/omarchy/sl7-lock.json and asks the lock for a
// preview. Started by omarchy-sl7-lock-settings, which links Omarchy's
// Commons and Ui and the lock's SettingsModel.js next to this file.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "SettingsModel.js" as Model
import "Edit.js" as Edit

ShellRoot {
  id: root

  readonly property string settingsPath: Quickshell.env("HOME") + "/.config/omarchy/sl7-lock.json"
  readonly property int previewSeconds: 6
  readonly property var rows: ["clock", "date", "battery", "user", "name", "picture", "background", "blur", "dim", "style", "footer"]
  readonly property var backgroundOptions: [
    { value: "desktop", label: "Blurred desktop" },
    { value: "wallpaper", label: "Wallpaper" }
  ]
  readonly property var styleOptions: [
    { value: "theme", label: "Theme" },
    { value: "pill", label: "Pill" },
    { value: "underline", label: "Underline" },
    { value: "filled", label: "Filled" }
  ]

  property string raw: ""
  property var values: Model.defaults()
  // False while the file cannot be read or parsed: nothing is written then.
  property bool writable: true
  property string fileError: ""
  property string lockNotice: ""
  property string message: ""
  property int cursor: 0
  property int pictureCursor: 0
  property int footerCursor: 0

  function load(text) {
    raw = text
    values = Model.parse(text)
    writable = Edit.object(text) !== null
    fileError = writable ? "" : "sl7-lock.json is not valid JSON, so it is left as it is. Fix or delete ~/.config/omarchy/sl7-lock.json."
  }

  function save(next) {
    if (!writable || next === null) return
    message = ""
    load(next)
    settingsFile.setText(next)
  }

  function set(key, value) {
    if (writable) save(Edit.update(raw, key, value))
  }

  function resetAll() {
    if (writable) save(Edit.reset(raw, Object.keys(Model.defaults())))
  }

  function cycle(options, current, step) {
    var i = 0
    for (var k = 0; k < options.length; k++) if (options[k].value === current) i = k
    return options[Math.max(0, Math.min(options.length - 1, i + step))].value
  }

  function setBlur(value) {
    set("blur", Math.max(Model.blurRange.min, Math.min(Model.blurRange.max, Math.round(value))))
  }

  readonly property int dimMinimum: values.background === "desktop" ? Model.dimRange.desktopMin : Model.dimRange.min

  function setDim(value) {
    var dim = Math.max(dimMinimum, Math.min(Model.dimRange.max, Math.round(value)))
    // Left alone at either end, dim stays unset and keeps following the background.
    if (dim !== Model.effectiveDim(values)) set("dim", dim)
  }

  function choosePicture() {
    if (!writable || pictureProc.running) return
    pictureProc.running = true
  }

  function preview() {
    if (previewProc.running) return
    message = ""
    previewProc.running = true
  }

  function adjust(step) {
    var row = rows[cursor]
    if (row === "clock" || row === "date" || row === "battery" || row === "user") set(row, step > 0)
    else if (row === "picture") pictureCursor = Math.max(0, Math.min(1, pictureCursor + step))
    else if (row === "background") set("background", cycle(backgroundOptions, values.background, step))
    else if (row === "blur") setBlur(values.blur + step * 10)
    else if (row === "dim") setDim(Model.effectiveDim(values) + step * 5)
    else if (row === "style") set("passwordStyle", cycle(styleOptions, values.passwordStyle, step))
    else if (row === "footer") footerCursor = Math.max(0, Math.min(2, footerCursor + step))
  }

  function activate() {
    var row = rows[cursor]
    if (row === "clock" || row === "date" || row === "battery" || row === "user") set(row, !values[row])
    else if (row === "name") nameField.forceActiveFocus()
    else if (row === "picture") pictureCursor === 0 ? choosePicture() : set("picture", "")
    else if (row === "background" || row === "style") adjustWrapped()
    else if (row === "footer") {
      if (footerCursor === 0) preview()
      else if (footerCursor === 1) resetAll()
      else Qt.quit()
    }
  }

  // Enter on a choice moves to the next one, and around from the last.
  function adjustWrapped() {
    var options = rows[cursor] === "style" ? styleOptions : backgroundOptions
    var current = rows[cursor] === "style" ? values.passwordStyle : values.background
    var next = cycle(options, current, 1)
    set(rows[cursor] === "style" ? "passwordStyle" : "background", next === current ? options[0].value : next)
  }

  FileView {
    id: settingsFile
    path: root.settingsPath
    blockLoading: true
    blockWrites: true
    atomicWrites: true
    watchChanges: true
    printErrors: false
    onLoaded: root.load(text())
    onLoadFailed: function(error) {
      root.load("")
      if (error !== FileViewError.FileNotFound) {
        root.writable = false
        root.fileError = "~/.config/omarchy/sl7-lock.json cannot be read."
      }
    }
    onFileChanged: reload()
    onSaveFailed: root.message = "Could not save ~/.config/omarchy/sl7-lock.json"
  }

  Process {
    id: pictureProc
    command: ["omarchy-menu-file", "Lock screen picture", Quickshell.env("SL7_PICTURE_DIRS") || Quickshell.env("HOME"),
      Model.pictureExtensions.join(" "), "--width", "800"]
    stdout: StdioCollector { id: pictureOut; waitForEnd: true }
    onExited: {
      var path = String(pictureOut.text || "").replace(/\n+$/, "")
      if (path.charAt(0) === "/") root.set("picture", path)
    }
  }

  Process {
    id: previewProc
    command: ["omarchy-shell", "lock", "previewTimed", String(root.previewSeconds)]
    stdout: StdioCollector { id: previewOut; waitForEnd: true }
    onExited: {
      if (String(previewOut.text || "").trim() !== "ok")
        root.message = "Preview needs the current SL7 lock screen: omarchy-sl7-faceunlock lock sl7"
    }
  }

  // Says so when the lock in use will not read these settings.
  Process {
    running: true
    command: ["omarchy-shell", "lock", "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var status = null
        try { status = JSON.parse(text) } catch (e) {}
        if (!status || status.sl7Lock !== true || !(status.settingsVersion >= 2))
          root.lockNotice = "The current SL7 lock screen is not in use. Changes are saved and apply after: omarchy-sl7-faceunlock lock sl7"
      }
    }
  }

  // One labeled line of the form, lit while the keyboard cursor is on it.
  component SettingRow: BorderSurface {
    id: line
    property string label: ""
    property bool current: false
    default property alias content: holder.data

    width: parent.width
    height: Math.max(Style.space(44), holder.childrenRect.height + Style.spacing.md * 2)
    radius: Style.cornerRadius
    color: current ? Style.hoverFillFor(Commons.Color.foreground, Commons.Color.accent) : "transparent"
    borderSpec: current ? Border.controlSpec("hover-cursor", Commons.Color.foreground, Commons.Color.accent) : Border.none()

    Text {
      textFormat: Text.PlainText
      anchors.left: parent.left
      anchors.leftMargin: Style.spacing.rowPaddingX
      anchors.verticalCenter: parent.verticalCenter
      text: line.label
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.subtitle
      font.bold: true
    }

    Item {
      id: holder
      anchors.right: parent.right
      anchors.rightMargin: Style.spacing.rowPaddingX
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width * 0.68
      height: childrenRect.height
    }
  }

  component AmountRow: SettingRow {
    id: amount
    property real value: 0
    property real minimum: 0
    property real maximum: 100
    signal picked(real value)

    PanelSlider {
      id: slider
      anchors.left: parent.left
      anchors.right: readout.left
      anchors.rightMargin: Style.spacing.md
      minimum: amount.minimum
      maximum: amount.maximum
      step: 5
      integer: true
      value: amount.value
      trackColor: Style.selectedFillFor(Commons.Color.foreground, Commons.Color.accent)
      onReleased: function(value) { amount.picked(value) }
    }

    Text {
      id: readout
      textFormat: Text.PlainText
      anchors.right: parent.right
      anchors.verticalCenter: slider.verticalCenter
      width: Style.space(48)
      horizontalAlignment: Text.AlignRight
      text: Math.round(slider.liveValue) + "%"
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }
  }

  FloatingWindow {
    id: window
    title: "Lock Screen Settings"
    color: Commons.Color.background
    implicitWidth: 620
    implicitHeight: 700
    // A fixed size is what makes Hyprland float it.
    minimumSize: Qt.size(620, 700)
    maximumSize: Qt.size(620, 700)

    onVisibleChanged: if (!visible) Qt.quit()

    PanelKeyCatcher {
      id: keys
      anchors.fill: parent
      blocked: nameField.activeFocus
      onMoveRequested: function(dx, dy) {
        if (dy !== 0) root.cursor = Math.max(0, Math.min(root.rows.length - 1, root.cursor + dy))
        else root.adjust(dx)
      }
      onTabRequested: function(direction) {
        root.cursor = (root.cursor + direction + root.rows.length) % root.rows.length
      }
      onActivateRequested: root.activate()
      onCloseRequested: Qt.quit()
      Component.onCompleted: forceActiveFocus()

      Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: Style.spacing.huge
        contentWidth: width
        contentHeight: form.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        // Keeps the keyboard cursor's row in view.
        function reveal(item) {
          if (!item) return
          var top = item.mapToItem(form, 0, 0).y
          if (top < contentY) contentY = top
          else if (top + item.height > contentY + height) contentY = top + item.height - height
        }

        Connections {
          target: root
          function onCursorChanged() {
            flick.reveal([clockRow, dateRow, batteryRow, userRow, nameRow, pictureRow,
              backgroundRow, blurRow, dimRow, styleRow, footerRow][root.cursor])
          }
        }

        Column {
          id: form
          width: flick.width
          spacing: Style.spacing.md

          Text {
            textFormat: Text.PlainText
            visible: text !== ""
            width: parent.width
            wrapMode: Text.WordWrap
            text: [root.fileError, root.lockNotice, root.message].filter(function(t) { return t !== "" }).join("\n")
            color: Commons.Color.urgent
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Toggle {
            id: clockRow
            width: parent.width
            label: "Clock"
            checked: root.values.clock
            hasCursor: root.rows[root.cursor] === "clock"
            onClicked: {
              keys.forceActiveFocus()
              root.cursor = root.rows.indexOf("clock")
              root.set("clock", !checked)
            }
          }

          Toggle {
            id: dateRow
            width: parent.width
            label: "Date"
            checked: root.values.date
            hasCursor: root.rows[root.cursor] === "date"
            onClicked: {
              keys.forceActiveFocus()
              root.cursor = root.rows.indexOf("date")
              root.set("date", !checked)
            }
          }

          Toggle {
            id: batteryRow
            width: parent.width
            label: "Battery level"
            checked: root.values.battery
            hasCursor: root.rows[root.cursor] === "battery"
            onClicked: {
              keys.forceActiveFocus()
              root.cursor = root.rows.indexOf("battery")
              root.set("battery", !checked)
            }
          }

          Toggle {
            id: userRow
            width: parent.width
            label: "Name and picture"
            checked: root.values.user
            hasCursor: root.rows[root.cursor] === "user"
            onClicked: {
              keys.forceActiveFocus()
              root.cursor = root.rows.indexOf("user")
              root.set("user", !checked)
            }
          }

          SettingRow {
            id: nameRow
            label: "Name"
            current: root.rows[root.cursor] === "name"

            TextField {
              id: nameField
              width: parent.width
              enabled: root.writable
              maximumLength: 64
              placeholderText: Quickshell.env("USER") || ""
              onTextEdited: root.set("userName", text)
              onAccepted: keys.forceActiveFocus()
              onActiveFocusChanged: if (activeFocus) root.cursor = root.rows.indexOf("name")
              Keys.onEscapePressed: keys.forceActiveFocus()
              Keys.onTabPressed: { keys.forceActiveFocus(); root.cursor += 1 }
              Keys.onBacktabPressed: { keys.forceActiveFocus(); root.cursor -= 1 }

              Binding on text {
                when: !nameField.activeFocus
                value: root.values.userName
                restoreMode: Binding.RestoreNone
              }
            }
          }

          SettingRow {
            id: pictureRow
            label: "Picture"
            current: root.rows[root.cursor] === "picture"

            Row {
              anchors.right: parent.right
              spacing: Style.spacing.md

              Text {
                textFormat: Text.PlainText
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Style.space(150))
                elide: Text.ElideMiddle
                text: root.values.picture === "" ? "Initial"
                  : Model.pictureUrl(root.values.picture, "/home") === "" ? "Not an image"
                  : root.values.picture.split("/").pop()
                color: Commons.Color.foreground
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }

              Button {
                text: "Choose"
                bordered: true
                hasCursor: pictureRow.current && root.pictureCursor === 0
                onClicked: root.choosePicture()
              }

              Button {
                text: "Remove"
                bordered: true
                hasCursor: pictureRow.current && root.pictureCursor === 1
                onClicked: root.set("picture", "")
              }
            }
          }

          SettingRow {
            id: backgroundRow
            label: "Background"
            current: root.rows[root.cursor] === "background"

            ButtonGroup {
              anchors.right: parent.right
              focusable: false
              options: root.backgroundOptions
              value: root.values.background
              onChanged: function(value) { root.set("background", value) }
            }
          }

          AmountRow {
            id: blurRow
            label: "Blur"
            current: root.rows[root.cursor] === "blur"
            minimum: Model.blurRange.min
            maximum: Model.blurRange.max
            value: root.values.blur
            onPicked: function(value) { root.setBlur(value) }
          }

          AmountRow {
            id: dimRow
            label: "Dim"
            current: root.rows[root.cursor] === "dim"
            minimum: root.dimMinimum
            maximum: Model.dimRange.max
            value: Model.effectiveDim(root.values)
            onPicked: function(value) { root.setDim(value) }
          }

          SettingRow {
            id: styleRow
            label: "Password box"
            current: root.rows[root.cursor] === "style"

            ButtonGroup {
              anchors.right: parent.right
              focusable: false
              options: root.styleOptions
              value: root.values.passwordStyle
              onChanged: function(value) { root.set("passwordStyle", value) }
            }
          }

          Row {
            id: footerRow
            anchors.right: parent.right
            topPadding: Style.spacing.md
            spacing: Style.spacing.md

            Button {
              text: "Preview"
              bordered: true
              hasCursor: root.rows[root.cursor] === "footer" && root.footerCursor === 0
              onClicked: root.preview()
            }

            Button {
              text: "Reset to defaults"
              bordered: true
              hasCursor: root.rows[root.cursor] === "footer" && root.footerCursor === 1
              onClicked: root.resetAll()
            }

            Button {
              text: "Close"
              bordered: true
              hasCursor: root.rows[root.cursor] === "footer" && root.footerCursor === 2
              onClicked: Qt.quit()
            }
          }
        }
      }
    }
  }
}
