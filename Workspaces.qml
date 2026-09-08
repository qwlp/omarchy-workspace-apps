import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import qs.Commons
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

  function workspaceById(id) {
    var values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) {
      if (values[i].id === id) return values[i]
    }
    return null
  }

  function workspaceIds() {
    var ids = [1, 2, 3, 4, 5]
    var values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) {
      var id = values[i].id
      if (id > 0 && id <= 10 && ids.indexOf(id) === -1) ids.push(id)
    }
    ids.sort(function(left, right) { return left - right })
    return ids
  }

  function focusWorkspace(id) {
    if (!root.bar) return
    root.bar.run("hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ workspace = \"" + id + "\" })"))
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
        title: root.boundedClientText(toplevel.title),
        address: root.safeToplevelAddress(toplevel.address)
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
    Hyprland.dispatch("focuswindow address:" + windowData.address)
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

  implicitWidth: grid.implicitWidth
  implicitHeight: grid.implicitHeight

  GridLayout {
    id: grid
    anchors.fill: parent
    columns: root.vertical ? 1 : root.workspaceIds().length
    columnSpacing: root.vertical ? 0 : Style.space(1)
    rowSpacing: root.vertical ? Style.space(2) : 0

    Repeater {
      model: root.workspaceIds()

      WidgetButton {
        id: workspaceButton
        required property int modelData
        readonly property var workspace: root.workspaceById(modelData)
        readonly property var apps: root.appsForWorkspace(workspace)
        readonly property bool focused: Hyprland.focusedWorkspace !== null
          && Hyprland.focusedWorkspace.id === modelData
        readonly property bool occupied: workspace !== null
          && workspace.toplevels.values.length > 0

        bar: root.bar
        text: ""
        labelVisible: false
        keepSpace: true
        hasVisualContent: true
        opacity: occupied || focused ? 1 : 0.5
        verticalPadding: 6
        fixedWidth: root.vertical
          ? root.barSize
          : workspaceContent.implicitWidth + Style.space(12)
        fixedHeight: root.vertical
          ? workspaceContent.implicitHeight + Style.space(12)
          : root.barSize
        onPressed: root.focusWorkspace(modelData)

        Grid {
          id: workspaceContent
          anchors.centerIn: parent
          readonly property int itemCount: workspaceButton.apps.length + 1
          rows: root.vertical ? itemCount : 1
          columns: root.vertical ? 1 : itemCount
          spacing: Style.space(4)

          Rectangle {
            width: Style.space(18)
            height: Style.space(18)
            radius: Style.space(5)
            color: workspaceButton.focused
              ? Qt.rgba(workspaceButton.foreground.r, workspaceButton.foreground.g,
                  workspaceButton.foreground.b, 0.18)
              : "transparent"

            Text {
              anchors.fill: parent
              text: workspaceButton.modelData === 10 ? "0" : String(workspaceButton.modelData)
              color: workspaceButton.foreground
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
              readonly property bool hovering: iconMouse.containsMouse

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
                width: Style.space(18)
                height: width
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

              MouseArea {
                id: iconMouse
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: appIcon.requestPreview()
                onExited: appIcon.scheduleClose()
                onClicked: {
                  previewPopup.open = false
                  root.focusToplevel(appIcon.modelData.windows[0])
                }
              }

              Timer {
                id: previewOpenTimer
                interval: 350
                onTriggered: previewPopup.open = true
              }

              Timer {
                id: previewCloseTimer
                interval: 180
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

                readonly property int itemWidth: Style.space(260)
                readonly property int itemHeight: Style.space(40)
                readonly property int itemSpacing: Style.space(8)
                readonly property int windowCount: appIcon.modelData.windows.length
                readonly property int primaryCapacity: Math.max(1, Math.floor(
                  ((root.vertical ? availableCardHeight : availableCardWidth) + itemSpacing)
                    / ((root.vertical ? itemHeight : itemWidth) + itemSpacing)))
                readonly property int primaryCount: Math.min(windowCount, primaryCapacity)
                readonly property int secondaryCount: Math.ceil(windowCount / primaryCapacity)

                contentWidth: root.vertical
                  ? secondaryCount * itemWidth + Math.max(0, secondaryCount - 1) * itemSpacing + padding * 2
                  : primaryCount * itemWidth + Math.max(0, primaryCount - 1) * itemSpacing + padding * 2
                contentHeight: root.vertical
                  ? primaryCount * itemHeight + Math.max(0, primaryCount - 1) * itemSpacing + padding * 2
                  : secondaryCount * itemHeight + Math.max(0, secondaryCount - 1) * itemSpacing + padding * 2

                onContainsMouseChanged: {
                  if (containsMouse) previewCloseTimer.stop()
                  else appIcon.scheduleClose()
                }

                Grid {
                  anchors.fill: parent
                  columns: Math.max(1, root.vertical
                    ? previewPopup.secondaryCount : previewPopup.primaryCount)
                  rows: Math.max(1, root.vertical
                    ? previewPopup.primaryCount : previewPopup.secondaryCount)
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
                        ? Style.hoverFillFor(workspaceButton.foreground, workspaceButton.activeColor)
                        : Qt.rgba(workspaceButton.foreground.r, workspaceButton.foreground.g,
                            workspaceButton.foreground.b, 0.04)
                      border.width: Hyprland.activeToplevel !== null
                        && modelData.address === String(Hyprland.activeToplevel.address || "")
                        ? Math.max(1, Style.space(2)) : 0
                      border.color: workspaceButton.activeColor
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
                          text: windowPreview.modelData.title || appIcon.modelData.appId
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
