import QtQuick
import QtQuick.Effects
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root

  property string backgroundPath: ""
  property string videoPosterPath: ""
  property int backgroundVersion: 0
  property string backgroundVersionPrefix: "v"
  property size wallpaperDecodeSize: Qt.size(0, 0)
  property bool fingerprintConfigured: false
  property bool fingerprintUnavailable: false
  property bool authenticatingPassword: false
  property string failureMessage: ""
  property int failedAttempts: 0
  property bool inputEnabled: true
  property bool loadBackground: true
  property string passwordText: ""
  property bool faceConfigured: false
  property bool authenticatingFace: false
  property bool faceError: false
  // In-memory still of this screen; empty means the wallpaper.
  property url backdropSource: ""
  property bool showClock: false
  property bool showDate: false
  property bool showBattery: false
  property bool showUser: false
  property string userName: ""
  property url userPicture: ""
  // "theme" (and anything unknown), "pill", "underline" or "filled". The
  // shapes of the last three follow Veil (fbnmtz/veil, MIT; see LICENSE).
  property string passwordStyle: "theme"
  // Share of the default blur, and the dim opacity (-1: the default).
  property real backdropBlur: 1
  property real backdropDim: -1
  property bool syncingPasswordText: false
  property bool viewReady: false

  // Whatever the settings say, the desktop still stays blurred and dimmed: these
  // floors, on top of Backdrop's 1/12 size capture, keep it unreadable.
  readonly property real blurScale: isFinite(backdropBlur) ? Math.max(0.5, Math.min(1.5, backdropBlur)) : 1
  readonly property bool dimChosen: isFinite(backdropDim) && backdropDim >= 0
  readonly property real desktopDim: dimChosen ? Math.max(0.2, Math.min(0.9, backdropDim)) : 0.45
  readonly property real wallpaperDim: dimChosen ? Math.min(0.9, backdropDim) : 0

  readonly property string placeholderText: Commons.I18n.t("lock.enterPassword")
  readonly property int fieldWidth: 381
  readonly property int fieldHeight: 67
  readonly property int outlineThickness: 3
  readonly property int fieldFontSize: Math.round(Style.font.heading * 1.125)
  readonly property int passwordDotFontSize: Math.round(Style.font.heading * 1.33)
  readonly property int passwordDotLetterSpacing: Math.round(Style.font.heading * 0.19)
  readonly property int faceIconSize: Math.round(fieldFontSize * 1.2)
  // Space to keep clear on each side of the field for the biometric icon
  // (icon width plus a gap) so the centered dots never run under it.
  readonly property real fingerprintReserve: faceConfigured ? faceIconSize + 12
    : (fingerprintConfigured ? Math.round(fingerprintIcon.implicitWidth + 12) : 0)
  // Shrink the dots to fit once the password outgrows the field, so every
  // keystroke stays visible — otherwise long passwords clip with no feedback.
  readonly property real passwordDotScale: dotMetrics.advanceWidth > 0
    ? Math.min(1, (passwordInput.width - 4) / dotMetrics.advanceWidth)
    : 1
  readonly property bool showPasswordCursor: inputEnabled && !authenticatingPassword && failureMessage.length === 0
  readonly property bool errorState: failureMessage.length > 0
  readonly property var inputBorderSpec: errorState
    ? Border.surfaceSpec("lock", "border-error", Commons.Color.lock.borderError, root.outlineThickness, "border-alpha")
    : Border.surfaceSpec("lock", "border-active", Commons.Color.lock.borderActive, root.outlineThickness, "border-alpha")

  // A video wallpaper shows its still poster: nothing plays behind the lock.
  readonly property bool video: Util.isVideoPath(root.backgroundPath)

  signal submitPassword(string password)
  signal passwordTextEdited(string password)
  signal clearFailureRequested()
  signal wakeRequested()
  signal faceUnlockRequested()
  signal faceUnlockCancelled()

  function forcePasswordFocus() {
    passwordInput.forceActiveFocus()
  }

  function clearPassword() {
    passwordTextEdited("")
  }

  // Waking a DPMS-blanked display can stall the compositor for seconds while
  // the monitor modesets, so the wake key's release arrives late and client-side
  // key repeat floods the field with that character. A held key has no business
  // typing a password; only holding Backspace/Delete to clear stays useful.
  function dropsAutoRepeat(key) {
    return key !== Qt.Key_Backspace && key !== Qt.Key_Delete
  }

  function syncPasswordText() {
    if (passwordInput.text === passwordText) return
    syncingPasswordText = true
    passwordInput.text = passwordText
    syncingPasswordText = false
  }

  // The field loses focus while a password is checked (it is disabled then),
  // and forcing focus onto it would not stick until the check ends.
  function restorePasswordFocus() {
    if (inputEnabled && passwordInput.enabled && !passwordInput.activeFocus) forcePasswordFocus()
  }

  onPasswordTextChanged: syncPasswordText()
  // Shake on a wrong password, not on initial construction or reset to 0.
  onFailedAttemptsChanged: {
    if (!viewReady) return
    if (failedAttempts > 0 && !Style.reduceMotion) {
      shakeAnimation.restart()
    } else {
      shakeAnimation.stop()
      shakeTransform.x = 0
    }
  }
  onInputEnabledChanged: {
    if (inputEnabled) Qt.callLater(forcePasswordFocus)
  }

  // A VT switch, which the NVIDIA driver forces around every suspend, takes the
  // keyboard away and Qt drops the field's focus with it. Nothing gives it back
  // when the keyboard returns, so typing went nowhere until the field was clicked.
  Window.onActiveFocusItemChanged: Qt.callLater(restorePasswordFocus)
  Component.onCompleted: {
    viewReady = true
    syncPasswordText()
    if (inputEnabled) Qt.callLater(forcePasswordFocus)
  }

  // Measures the masked password at full size; passwordDotScale compares this
  // against the field width to decide how far the dots must shrink to fit.
  TextMetrics {
    id: dotMetrics
    font.family: Style.font.family
    font.pixelSize: root.passwordDotFontSize
    font.letterSpacing: root.passwordDotLetterSpacing
    text: "●".repeat(passwordInput.text.length)
  }

  // Not SystemClock: its next tick is scheduled before suspend and keeps the
  // old countdown after wake, so the lock screen showed hours-old time. This
  // re-reads the wall clock every few seconds and only publishes a new value
  // when the minute changes.
  Timer {
    id: clock
    property date date: new Date()
    interval: 5000
    repeat: true
    running: root.showClock || root.showDate
    triggeredOnStart: true
    onTriggered: {
      const now = new Date()
      if (Math.floor(now.getTime() / 60000) !== Math.floor(date.getTime() / 60000))
        date = now
    }
  }

  Rectangle {
    anchors.fill: parent
    color: Commons.Color.background

    BackgroundMedia {
      id: wallpaper
      objectName: "lockWallpaper"
      anchors.fill: parent
      path: root.loadBackground ? (root.video ? root.videoPosterPath : root.backgroundPath) : ""
      version: root.backgroundVersion
      versionPrefix: root.backgroundVersionPrefix
      // Decode only once sized, at the lock's own size: an unsized first
      // request decoded the file at its native resolution, then again once
      // sized. That size is what the lock service keeps decoded ahead of the
      // lock, so the first frame has the wallpaper.
      cached: true
      constrainDecode: true
      decodeSize: root.wallpaperDecodeSize.width > 0 && root.wallpaperDecodeSize.height > 0
        ? root.wallpaperDecodeSize
        : Qt.size(width, height)
    }

    MultiEffect {
      anchors.fill: wallpaper
      source: wallpaper
      autoPaddingEnabled: false
      blurEnabled: root.loadBackground && wallpaper.ready
      blur: 1.0
      blurMax: 128
      blurMultiplier: 1.25 * root.blurScale
      contrast: -0.08
    }

    // The desktop still over the wallpaper, only ever drawn blurred and dimmed.
    Image {
      id: backdrop
      anchors.fill: parent
      // Left cached: a grab result is only found through the pixmap cache.
      source: root.loadBackground ? root.backdropSource : ""
      smooth: true
      visible: false
    }

    MultiEffect {
      objectName: "lockBackdrop"
      anchors.fill: backdrop
      source: backdrop
      visible: backdrop.status === Image.Ready
      autoPaddingEnabled: false
      blurEnabled: true
      blur: 1.0
      blurMax: 64
      blurMultiplier: 1.5 * root.blurScale
    }

    Rectangle {
      anchors.fill: parent
      visible: opacity > 0
      color: Commons.Color.background
      opacity: backdrop.status === Image.Ready ? root.desktopDim : root.wallpaperDim
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      onClicked: { root.wakeRequested(); root.forcePasswordFocus() }
      onPositionChanged: root.wakeRequested()
    }

    Column {
      anchors.bottom: inputField.top
      anchors.bottomMargin: 48
      anchors.horizontalCenter: inputField.horizontalCenter
      spacing: 4

      Text {
        objectName: "lockClock"
        textFormat: Text.PlainText
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.showClock
        text: clock.date.toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat)
        color: Commons.Color.lock.text
        font.family: Style.font.family
        font.pixelSize: Style.font.displayLarge * 3
      }

      Text {
        objectName: "lockDate"
        textFormat: Text.PlainText
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.showDate
        text: clock.date.toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), Locale.LongFormat)
        color: Commons.Color.lock.text
        font.family: Style.font.family
        font.pixelSize: Style.font.heading
      }

      // Own files behind loaders: if one fails, the lock shows without it.
      Loader {
        id: userLoader
        anchors.horizontalCenter: parent.horizontalCenter
        active: root.showUser
        visible: active
        source: active ? "UserBadge.qml" : ""
      }

      Binding { target: userLoader.item; property: "name"; value: root.userName; when: userLoader.status === Loader.Ready }
      Binding { target: userLoader.item; property: "picture"; value: root.userPicture; when: userLoader.status === Loader.Ready }
    }

    Loader {
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.margins: 24
      active: root.showBattery
      source: active ? "BatteryStatus.qml" : ""
    }

    BorderSurface {
      id: inputField
      width: root.fieldWidth
      height: root.fieldHeight
      anchors.centerIn: parent
      color: root.passwordStyle === "underline" ? "transparent" : Commons.Color.lock.background
      // "filled" has no border until there is an error to show.
      borderSpec: root.passwordStyle === "underline" ? Border.withWidth(root.inputBorderSpec, "0 0 " + root.outlineThickness + " 0")
        : root.passwordStyle === "filled" && !root.errorState ? Border.none()
        : root.inputBorderSpec
      radius: root.passwordStyle === "pill" ? height / 2
        : root.passwordStyle === "underline" ? 0
        : Style.cornerRadius
      clip: true

      transform: Translate {
        id: shakeTransform

        // A head shaking no: four swings that die down, 250ms in all.
        SequentialAnimation on x {
          id: shakeAnimation
          running: false
          NumberAnimation { to: -14; duration: Style.duration(45); easing.type: Easing.OutQuad }
          NumberAnimation { to: 12; duration: Style.duration(65); easing.type: Easing.InOutSine }
          NumberAnimation { to: -8; duration: Style.duration(55); easing.type: Easing.InOutSine }
          NumberAnimation { to: 4; duration: Style.duration(45); easing.type: Easing.InOutSine }
          NumberAnimation { to: 0; duration: Style.duration(40); easing.type: Easing.OutQuad }
        }
      }

      TextInput {
        id: passwordInput
        anchors.fill: parent
        anchors.topMargin: inputField.borderTop
        // Reserve the fingerprint icon's width on both sides so the centered
        // dots stay symmetric and never slide under the icon as they grow.
        anchors.rightMargin: inputField.borderRight + 18 + root.fingerprintReserve
        anchors.bottomMargin: inputField.borderBottom
        anchors.leftMargin: inputField.borderLeft + 18 + root.fingerprintReserve
        verticalAlignment: TextInput.AlignVCenter
        horizontalAlignment: TextInput.AlignHCenter
        activeFocusOnPress: true
        clip: true
        enabled: root.inputEnabled && !root.authenticatingPassword
        readOnly: root.authenticatingPassword
        echoMode: TextInput.Password
        passwordCharacter: "\u25CF"
        passwordMaskDelay: 0
        color: Commons.Color.lock.text
        selectionColor: Commons.Color.lock.selection
        selectedTextColor: Commons.Color.lock.text
        font.family: Style.font.family
        font.pixelSize: text.length > 0 ? Math.max(1, Math.floor(root.passwordDotFontSize * root.passwordDotScale)) : root.fieldFontSize
        font.letterSpacing: text.length > 0 ? root.passwordDotLetterSpacing * root.passwordDotScale : 0
        cursorVisible: activeFocus && root.showPasswordCursor && text.length > 0
        cursorDelegate: Rectangle {
          width: 2
          color: Commons.Color.lock.text
          visible: passwordInput.cursorVisible
        }

        onTextChanged: {
          if (!root.syncingPasswordText) root.passwordTextEdited(text)
          if (text.length > 0) {
            root.wakeRequested()
          }
          if (text.length > 0 && root.failureMessage.length > 0) root.clearFailureRequested()
        }

        onAccepted: {
          var submitted = root.passwordText
          root.passwordTextEdited("")
          if (submitted.length > 0) root.submitPassword(submitted)
        }

        Keys.onPressed: function(event) {
          root.wakeRequested()
          if (event.isAutoRepeat && root.dropsAutoRepeat(event.key)) {
            event.accepted = true
            return
          }
          if (event.key === Qt.Key_Escape && root.authenticatingFace) {
            root.faceUnlockCancelled()
            event.accepted = true
            return
          }
          if (event.key === Qt.Key_Escape || (event.modifiers & Qt.ControlModifier && event.key === Qt.Key_U)) {
            root.passwordTextEdited("")
            event.accepted = true
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        anchors.fill: passwordInput
        text: root.authenticatingPassword ? Commons.I18n.t("lock.checking")
          : root.authenticatingFace ? Commons.I18n.t("lock.sl7.lookingForFace", "Looking for your face…")
          : (root.failureMessage.length > 0 ? root.failureMessage : root.placeholderText)
        visible: passwordInput.text.length === 0
        color: root.authenticatingPassword || root.authenticatingFace ? Commons.Color.lock.text : (root.failureMessage.length > 0 ? Commons.Color.lock.textError : Commons.Color.lock.placeholder)
        font.family: Style.font.family
        font.pixelSize: root.fieldFontSize
        font.italic: !root.authenticatingPassword && !root.authenticatingFace && root.failureMessage.length > 0
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
      }

      // Fingerprint hint pinned inside the field's right edge when a sensor is
      // enrolled, so the user knows they can touch to unlock instead of typing.
      // Matches hyprlock, which draws its fingerprint icon in the same spot.
      // A reader the shell cannot reach crosses out rather than disappears, so
      // it stops inviting touches that can never unlock.
      Text {
        id: fingerprintIcon
        objectName: "fingerprintIndicator"
        textFormat: Text.PlainText
        anchors.right: parent.right
        anchors.rightMargin: inputField.borderRight + 18
        anchors.verticalCenter: parent.verticalCenter
        // The face icon takes this slot; fingerprint unlock keeps running.
        visible: root.fingerprintConfigured && !root.faceConfigured
        text: root.fingerprintUnavailable ? "󰺱" : "󰈷"
        color: root.fingerprintUnavailable ? Commons.Color.lock.textError : Commons.Color.lock.placeholder
        font.family: Style.font.family
        font.pixelSize: Math.round(root.fieldFontSize * 1.1)
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
      }

      // Face unlock, in the same slot: click to scan, click again to cancel.
      Item {
        id: faceIcon
        objectName: "faceUnlockButton"
        anchors.right: parent.right
        anchors.rightMargin: inputField.borderRight + 18
        anchors.verticalCenter: parent.verticalCenter
        width: root.faceIconSize
        height: root.faceIconSize
        visible: root.faceConfigured

        readonly property color tint: root.faceError ? Commons.Color.lock.textError
          : root.authenticatingFace ? Commons.Color.lock.borderActive
          : faceArea.containsMouse ? Commons.Color.lock.text
          : Commons.Color.lock.placeholder

        Image {
          id: faceImage
          anchors.fill: parent
          source: "biometric-line.svg"
          fillMode: Image.PreserveAspectFit
          sourceSize.width: Math.round(root.faceIconSize * Screen.devicePixelRatio)
          sourceSize.height: Math.round(root.faceIconSize * Screen.devicePixelRatio)
          // Kept as a hidden layer so the effect can sample it as a texture.
          visible: false
          layer.enabled: true
        }

        // Paint the theme colour through the icon's alpha, as the tray does:
        // MultiEffect colorization would keep the source's lightness.
        Rectangle {
          anchors.fill: faceImage
          color: faceIcon.tint
          visible: faceImage.status === Image.Ready
          layer.enabled: visible
          layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: faceImage
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
          }
        }

        // Stands in if the SVG is missing or does not load.
        Text {
          textFormat: Text.PlainText
          anchors.centerIn: parent
          visible: faceImage.status === Image.Error
          text: "󰩉"
          color: faceIcon.tint
          font.family: Style.font.family
          font.pixelSize: root.faceIconSize
        }

        SequentialAnimation on opacity {
          running: root.authenticatingFace && !Style.reduceMotion
          loops: Animation.Infinite
          onRunningChanged: if (!running) faceIcon.opacity = 1
          NumberAnimation { to: 0.4; duration: Style.duration(500); easing.type: Easing.InOutSine }
          NumberAnimation { to: 1; duration: Style.duration(500); easing.type: Easing.InOutSine }
        }

        MouseArea {
          id: faceArea
          anchors.centerIn: parent
          width: root.faceIconSize + 24
          height: inputField.height
          enabled: root.inputEnabled && !root.authenticatingPassword
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onPositionChanged: root.wakeRequested()
          onClicked: {
            root.wakeRequested()
            root.forcePasswordFocus()
            if (root.authenticatingFace) root.faceUnlockCancelled()
            else root.faceUnlockRequested()
          }
        }
      }
    }

    // The crossed-out icon has no meaning to a user who has never seen it — it
    // is not intuitive that it signals a broken reader — so the words carry the
    // explanation and the icon only reinforces it.
    Text {
      objectName: "fingerprintUnavailableNotice"
      textFormat: Text.PlainText
      anchors.top: inputField.bottom
      anchors.topMargin: 18
      anchors.horizontalCenter: inputField.horizontalCenter
      visible: root.fingerprintConfigured && root.fingerprintUnavailable
      text: Commons.I18n.t("lock.fingerprintUnavailable")
      color: Commons.Color.lock.textError
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
      font.italic: true
      horizontalAlignment: Text.AlignHCenter
    }
  }
}
