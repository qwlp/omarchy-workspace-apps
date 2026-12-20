import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "io.github.qwlp.workspace-apps"
  readonly property int maxClientTextLength: 256
  readonly property int maxAppsPerWorkspace: 16
  readonly property int maxWindowsPerApp: 32
  readonly property int maxWindowsPerWorkspace: 64
  readonly property int maxToplevelsInspectedPerWorkspace: 128
  readonly property var appLibrary: root.bar && root.bar.shell
    ? root.bar.shell.appLibrary : null

  function boundedClientText(value) {
    return String(value || "")
      .slice(0, maxClientTextLength)
      .replace(/[\u0000-\u001f\u007f-\u009f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]/g, " ")
  }

  function safeToplevelAddress(value) {
    var address = String(value || "")
    return /^0x[0-9a-fA-F]{1,16}$/.test(address) ? address : ""
  }

  // Hyprland IPC supplies the 0x-prefixed address expected by hl.get_window.
  function windowAddress(client) {
    if (!client) return ""
    const ipcAddress = safeToplevelAddress(client.lastIpcObject?.address)
    if (ipcAddress) return ipcAddress
    const raw = String(client.address || "")
    return safeToplevelAddress(raw.startsWith("0x") ? raw : "0x" + raw)
  }

  readonly property string activeAddress: windowAddress(Hyprland.activeToplevel)

  // Every monitor has workspaces 1-10 of its own, which Hyprland numbers in a
  // block of ten per monitor: 1-10, 11-20, and so on (see
  // default/hypr/monitor-workspaces.lua). Each bar shows its own monitor's block,
  // numbered 1-10, and the one that monitor shows, whichever monitor has focus.
  readonly property int slots: 10

  readonly property var monitor: {
    var window = root.QsWindow.window
    var screen = window ? window.screen : null
    return screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor
  }
  readonly property string monitorName: root.monitor ? root.monitor.name : ""

  // Connector -> block, from the file Hyprland keeps them in.
  property var blocks: ({})

  function readBlocks(text) {
    var next = {}
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var fields = lines[i].split("\t")
      if (fields.length >= 3 && fields[1] !== "") next[fields[1]] = parseInt(fields[0], 10)
    }
    root.blocks = next
  }

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/monitor-workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readBlocks(text())
    onLoadFailed: root.readBlocks("")
  }

  function blockOf(id) {
    return Math.floor((id - 1) / root.slots)
  }

  function slotOf(id) {
    return (id - 1) % root.slots + 1
  }

  function activeWorkspaceId() {
    return root.monitor && root.monitor.activeWorkspace ? root.monitor.activeWorkspace.id : -1
  }

  // Until Hyprland has written the file, the workspace a monitor shows is in
  // its own block.
  readonly property int block: {
    var block = root.blocks[root.monitorName]
    if (block !== undefined) return block
    var active = root.activeWorkspaceId()
    return active > 0 ? root.blockOf(active) : 0
  }

  function workspaceById(id) {
    var values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) {
      if (values[i].id === id) return values[i]
    }
    return null
  }

  function workspaceIds() {
    var base = root.block * root.slots
    var ids = [base + 1, base + 2, base + 3, base + 4, base + 5]
    var guests = []
    var values = Hyprland.workspaces.values

    for (var i = 0; i < values.length; i++) {
      var id = values[i].id
      if (id <= 0) continue
      if (root.blockOf(id) === root.block) {
        if (ids.indexOf(id) === -1) ids.push(id)
      } else if (values[i].monitor && values[i].monitor.name === root.monitorName) {
        guests.push(id)
      }
    }

    ids.sort(function(left, right) { return left - right })
    guests.sort(function(left, right) { return left - right })
    return ids.concat(guests)
  }

  function dispatch(expression) {
    if (root.bar) root.bar.run("hyprctl dispatch " + Util.shellQuote(expression))
  }

  function focusWorkspace(id) {
    if (root.blockOf(id) === root.block) {
      root.dispatch("o.workspaces.focus(" + root.slotOf(id) + ", \"" + root.monitorName + "\")")
    } else {
      root.dispatch("hl.dsp.focus({ workspace = \"" + id + "\" })")
    }
  }

  function appsForWorkspace(workspace) {
    if (!workspace) return []
    var toplevels = workspace.toplevels.values
    var byId = ({})
    var apps = []
    var modeledWindowCount = 0

    var inspectionCount = Math.min(toplevels.length, root.maxToplevelsInspectedPerWorkspace)
    for (var i = 0; i < inspectionCount; i++) {
      if (modeledWindowCount >= root.maxWindowsPerWorkspace) break
      var toplevel = toplevels[i]
      var ipc = toplevel.lastIpcObject || ({})
      var appId = root.boundedClientText((toplevel.wayland ? toplevel.wayland.appId : "")
        || ipc.class || ipc.initialClass).trim()
      if (!appId) appId = "application-x-executable"
      // Prefix client-controlled keys so names such as "constructor" and
      // "__proto__" cannot resolve properties inherited from Object.prototype.
      var appKey = "$" + appId
      var app = byId[appKey]
      if (!app) {
        if (apps.length >= root.maxAppsPerWorkspace) continue
        app = { appId: appId, windows: [] }
        byId[appKey] = app
        apps.push(app)
      }
      if (app.windows.length >= root.maxWindowsPerApp) continue
      app.windows.push({
        client: toplevel,
        address: root.windowAddress(toplevel)
      })
      modeledWindowCount++
    }

    apps.sort(function(left, right) {
      return left.appId.localeCompare(right.appId)
    })
    return apps
  }

  function focusToplevel(windowData) {
    if (!windowData || !windowData.address) return
    Hyprland.dispatch('hl.dsp.focus({window = hl.get_window("address:' + windowData.address + '")})')
  }

  function iconForApp(appId) {
    var entry = DesktopEntries.heuristicLookup(appId)
    if (!entry) {
      var needle = String(appId || "").toLowerCase()
      var entries = DesktopEntries.applications.values
      for (var i = 0; i < entries.length; i++) {
        var candidate = entries[i]
        var id = String(candidate.id || "").toLowerCase()
        var startupClass = String(candidate.startupClass || "").toLowerCase()
        if (id === needle || id.indexOf(needle + "-") === 0
            || startupClass === needle || startupClass.indexOf(needle + "-") === 0) {
          entry = candidate
          break
        }
      }
    }
    if (!entry || !entry.icon) {
      return root.appLibrary
        ? root.appLibrary.iconSource("application-x-executable")
        : Quickshell.iconPath("application-x-executable", true)
    }
    var icon = String(entry.icon)
    if (root.appLibrary) return root.appLibrary.iconSource(icon)
    return icon.charAt(0) === "/"
      ? "file://" + icon : Quickshell.iconPath(icon, true)
  }

  Component.onCompleted: {
    if (root.appLibrary) root.appLibrary.refreshIcons()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "configreloaded") {
        Hyprland.refreshMonitors()
        Hyprland.refreshWorkspaces()
      }
      // Quickshell credits every workspace switch to the focused monitor, as
      // the event doesn't say which one switched, and misses the workspace a
      // monitor falls back to when its own is moved away. Moving workspaces
      // between monitors switches the others, so ask Hyprland for the truth.
      // A workspace that changes number is only learned by asking too. Every
      // bar shares what Hyprland answers, so one asks after a plain switch.
      var switched = name === "workspacev2" && root.monitor !== null && root.monitor.focused
      if (switched || name === "moveworkspacev2" || name === "changeworkspaceid") {
        Hyprland.refreshMonitors()
        Hyprland.refreshWorkspaces()
      }
    }
  }


  readonly property var visibleIds: workspaceIds()
  readonly property color accent: Commons.Color.accent
  readonly property color ink: accent.hslLightness > 0.55 ? "#111111" : "#ffffff"

  implicitWidth: grid.implicitWidth
  implicitHeight: grid.implicitHeight

  GridLayout {
    id: grid
    anchors.fill: parent
    columns: root.vertical ? 1 : root.visibleIds.length
    columnSpacing: root.vertical ? 0 : Style.space(4)
    rowSpacing: root.vertical ? Style.space(4) : 0

    Repeater {
      model: root.visibleIds

      WidgetButton {
        id: workspaceButton
        required property int modelData
        readonly property var workspace: root.workspaceById(modelData)
        readonly property var apps: root.appsForWorkspace(workspace)
        readonly property bool focused: root.activeWorkspaceId() === modelData
        readonly property bool occupied: workspace !== null
          && workspace.toplevels.values.length > 0

        bar: root.bar
        text: ""
        labelVisible: false
        keepSpace: true
        hasVisualContent: true
        HoverHandler { id: groupHover }
        readonly property color tint: focused ? root.accent : foreground
        readonly property int inset: occupied ? Style.space(10) : Style.space(6)
        fixedWidth: root.vertical ? root.barSize : workspaceContent.implicitWidth + inset
        fixedHeight: root.vertical ? workspaceContent.implicitHeight + inset : root.barSize
        interactive: false

        Rectangle {
          anchors.centerIn: parent
          width: root.vertical ? Style.space(24) : parent.width
          height: root.vertical ? parent.height : Style.space(24)
          radius: Style.space(8)
          color: Qt.alpha(workspaceButton.tint, (workspaceButton.focused ? 0.16
            : workspaceButton.occupied ? 0.065 : 0) + (groupHover.hovered ? 0.09 : 0))
          border.width: workspaceButton.focused ? 1 : 0
          border.color: Qt.alpha(root.accent, 0.55)
          Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
        }

        Grid {
          id: workspaceContent
          anchors.centerIn: parent
          readonly property int itemCount: workspaceButton.apps.length + 1
          rows: root.vertical ? itemCount : 1
          columns: root.vertical ? 1 : itemCount
          spacing: Style.space(3)

          Rectangle {
            width: Style.space(18)
            height: Style.space(18)
            radius: Style.space(5)
            color: workspaceButton.focused ? root.accent : "transparent"

            WidgetButton {
              anchors.centerIn: parent
              fixedWidth: root.vertical ? root.barSize : parent.width + Style.space(3)
              fixedHeight: root.vertical ? parent.height + Style.space(3) : root.barSize
              bar: root.bar
              labelVisible: false
              hasVisualContent: true
              onPressed: root.focusWorkspace(workspaceButton.modelData)
            }

            Text {
              anchors.fill: parent
              text: root.slotOf(workspaceButton.modelData) === 10 ? "0" : String(root.slotOf(workspaceButton.modelData))
              color: workspaceButton.focused ? root.ink : workspaceButton.foreground
              opacity: workspaceButton.occupied || workspaceButton.focused || groupHover.hovered ? 1 : 0.55
              font.family: workspaceButton.fontFamily
              font.pixelSize: Style.font.body
              font.bold: workspaceButton.focused
              renderType: Text.NativeRendering
              horizontalAlignment: Text.AlignHCenter
              verticalAlignment: Text.AlignVCenter
            }
          }

          Repeater {
            model: workspaceButton.apps

            Item {
              id: appIcon
              required property var modelData
              width: Style.space(18)
              height: Style.space(18)
              readonly property bool hovering: iconHover.hovered

              function requestPreview() {
                previewCloseTimer.stop()
                previewOpenTimer.restart()
              }

              function scheduleClose() {
                previewOpenTimer.stop()
                previewCloseTimer.restart()
              }

              function close() {
                previewOpenTimer.stop()
                previewCloseTimer.stop()
                previewPopup.open = false
              }

              Image {
                anchors.centerIn: parent
                width: Style.space(16)
                height: width
                scale: appIcon.hovering ? 1.12 : 1
                Behavior on scale { NumberAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic } }
                source: root.iconForApp(parent.modelData.appId)
                // Use a modest 2x source. Very large sources plus mipmapping
                // blur fine icon details at status-bar sizes.
                sourceSize.width: Math.max(32, Math.round(appIcon.width * Screen.devicePixelRatio * 2))
                sourceSize.height: Math.max(32, Math.round(appIcon.height * Screen.devicePixelRatio * 2))
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
                mipmap: false
              }

              Rectangle {
                visible: appIcon.modelData.windows.length > 1
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: -Style.space(2)
                height: Style.space(10)
                width: Math.max(height, countLabel.implicitWidth + Style.space(3))
                radius: height / 2
                color: root.accent
                Text {
                  id: countLabel
                  anchors.centerIn: parent
                  text: I18n.formatNumber(appIcon.modelData.windows.length)
                  font.bold: true
                  font.pixelSize: Style.space(8)
                  color: root.ink
                }
              }

              // The bar forwards clicks through its registered WidgetButtons.
              // Keep the number and each app as separate, non-overlapping targets.
              WidgetButton {
                anchors.centerIn: parent
                bar: root.bar
                labelVisible: false
                hasVisualContent: true
                fixedWidth: root.vertical ? root.barSize : parent.width + Style.space(3)
                fixedHeight: root.vertical ? parent.height + Style.space(3) : root.barSize
                HoverHandler {
                  id: iconHover
                  onHoveredChanged: {
                    if (hovered) appIcon.requestPreview()
                    else appIcon.scheduleClose()
                  }
                }
                onPressed: function(button) {
                  if (button !== Qt.LeftButton) return
                  appIcon.close()
                  const windows = appIcon.modelData.windows
                  const current = windows.findIndex(w => w.address && w.address === root.activeAddress)
                  root.focusToplevel(windows[(current + 1) % windows.length])
                }
              }

              Timer {
                id: previewOpenTimer
                interval: 350
                onTriggered: if (appIcon.hovering) previewPopup.open = true
              }

              Timer {
                id: previewCloseTimer
                interval: 320
                onTriggered: {
                  if (!appIcon.hovering && !previewPopup.containsMouse)
                    previewPopup.open = false
                }
              }

              PopupCard {
                id: previewPopup
                anchorItem: appIcon
                bar: root.bar
                owner: appIcon
                triggerMode: "hover"
                padding: Style.space(8)

                readonly property int itemWidth: Math.min(Style.space(280), availableCardWidth - padding * 2)
                readonly property int itemHeight: Style.space(32)
                readonly property int itemSpacing: Style.space(3)
                readonly property int windowCount: appIcon.modelData.windows.length
                readonly property int capacity: Math.max(1, Math.floor(
                  (availableCardHeight - padding * 2 + itemSpacing) / (itemHeight + itemSpacing)))
                readonly property int rowCount: Math.min(windowCount, capacity)
                readonly property int columnCount: Math.ceil(windowCount / capacity)
                contentWidth: columnCount * (itemWidth + itemSpacing) - itemSpacing + padding * 2
                contentHeight: rowCount * (itemHeight + itemSpacing) - itemSpacing + padding * 2

                onContainsMouseChanged: {
                  if (containsMouse) previewCloseTimer.stop()
                  else appIcon.scheduleClose()
                }

                Grid {
                  anchors.fill: parent
                  flow: Grid.TopToBottom
                  columns: previewPopup.columnCount
                  rows: previewPopup.rowCount
                  spacing: previewPopup.itemSpacing

                  Repeater {
                    model: appIcon.modelData.windows

                    Rectangle {
                      id: windowPreview
                      required property var modelData
                      width: previewPopup.itemWidth
                      height: previewPopup.itemHeight
                      radius: Style.cornerRadius
                      color: previewMouse.containsMouse
                        ? Style.hoverFillFor(workspaceButton.foreground, root.accent)
                        : Qt.rgba(workspaceButton.foreground.r, workspaceButton.foreground.g,
                            workspaceButton.foreground.b, 0.04)
                      border.width: root.activeAddress !== ""
                        && modelData.address === root.activeAddress
                        ? 1 : 0
                      border.color: root.accent
                      clip: true

                      Row {
                        anchors.fill: parent
                        anchors.leftMargin: Style.space(8)
                        anchors.rightMargin: Style.space(8)
                        spacing: Style.space(6)

                        Image {
                          anchors.verticalCenter: parent.verticalCenter
                          width: Style.space(20)
                          height: width
                          source: root.iconForApp(appIcon.modelData.appId)
                          sourceSize.width: Math.max(40, Math.round(windowPreview.height * Screen.devicePixelRatio * 2))
                          sourceSize.height: Math.max(40, Math.round(windowPreview.height * Screen.devicePixelRatio * 2))
                          fillMode: Image.PreserveAspectFit
                          smooth: true
                          mipmap: false
                        }

                        Text {
                          anchors.verticalCenter: parent.verticalCenter
                          width: parent.width - Style.space(26)
                          text: root.boundedClientText(windowPreview.modelData.client?.title) || appIcon.modelData.appId
                          textFormat: Text.PlainText
                          color: workspaceButton.foreground
                          font.family: workspaceButton.fontFamily
                          font.pixelSize: Style.font.bodySmall
                          elide: Text.ElideRight
                        }
                      }

                      MouseArea {
                        id: previewMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                          previewPopup.open = false
                          root.focusToplevel(windowPreview.modelData)
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
