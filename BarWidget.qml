import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// A bar icon that opens a small popup menu with three actions: save the
// current window/workspace layout, restore a previously saved one, and
// bulk-close every window (behind a confirm step, since it can't be undone).
//
// The popup also previews what's on disk — which workspaces were saved and
// what runs on each — so Restore isn't a blind action.
//
// The action list and the close-confirm view are two separate PopupCards
// (only one open at a time), not one PopupCard resized in place between
// them — matching how Tray.qml's manage/menu popups are split, and avoiding
// resizing an already-open popup window.
BarWidget {
  id: root
  moduleName: "io.github.pathogen-dev.workspace-layouts"

  property bool popupOpen: false
  property bool confirmingClose: false
  property var savedEntries: []

  // The scripts ship inside the plugin, so they always match this version of it.
  readonly property string binDir: decodeURIComponent(String(Qt.resolvedUrl("bin")).replace(/^file:\/\//, ""))
  readonly property string savedPath: Quickshell.env("HOME") + "/.local/state/omarchy/workspace-layouts/saved.json"
  readonly property var savedGroups: buildGroups(savedEntries)
  readonly property bool hasSaved: savedEntries.length > 0
  readonly property string summaryText: hasSaved
    ? plural(savedEntries.length, "window") + " across " + plural(savedGroups.length, "workspace")
    : "No layout saved yet"

  // PopupCard's "owner" contract: outside-click dismissal routes here.
  function close() {
    popupOpen = false
    confirmingClose = false
  }

  function runScript(name) {
    root.bar.run("'" + (binDir + "/" + name).replace(/'/g, "'\\''") + "'")
  }

  function plural(count, noun) {
    return count + " " + noun + (count === 1 ? "" : "s")
  }

  function parseEntries(raw) {
    try {
      var data = JSON.parse(raw)
      return Array.isArray(data) ? data : []
    } catch (e) {
      return []
    }
  }

  function basename(path) {
    var text = String(path || "")
    var slash = text.lastIndexOf("/")
    return slash !== -1 ? text.substring(slash + 1) : text
  }

  // Name a saved entry the way its owner would: for a terminal the program it
  // was told to run (argv after -e), otherwise the binary itself. An
  // interpreter names its script instead, so `python ranger` reads "ranger".
  function appLabel(argv) {
    if (!Array.isArray(argv) || argv.length === 0) return "?"
    var dashE = argv.indexOf("-e")
    var at = dashE !== -1 && dashE + 1 < argv.length ? dashE + 1 : 0
    var name = basename(argv[at])
    var shells = ["bash", "sh", "zsh", "fish"]
    var interpreters = shells.concat(["python", "python3", "perl", "ruby", "node"])
    if (interpreters.indexOf(name) === -1) return name || "?"

    var next = at + 1
    while (next < argv.length && argv[next].charAt(0) === "-" && argv[next] !== "-c" && argv[next] !== "-m") next++
    if (next >= argv.length) return name
    if (argv[next] === "-m") return argv[next + 1] || name
    if (argv[next] !== "-c") return basename(argv[next]) || name
    if (shells.indexOf(name) === -1) return name

    // `sh -c <script> <$0> <$1>...`: a wrapper script is handed what it wraps
    // as $1 (Omarchy's agent windows do this). Without one, a script that is
    // a single command is named by that command.
    if (next + 3 < argv.length) return basename(argv[next + 3]) || name
    var script = String(argv[next + 1] || "").trim()
    return script && !/[;&|\n]/.test(script) ? basename(script.split(/\s+/)[0]) : name
  }

  function buildGroups(entries) {
    var byWorkspace = {}
    var order = []
    for (var i = 0; i < entries.length; i++) {
      var ws = Number(entries[i].workspace)
      if (!isFinite(ws)) continue
      if (!byWorkspace[ws]) {
        byWorkspace[ws] = []
        order.push(ws)
      }
      byWorkspace[ws].push(appLabel(entries[i].argv))
    }
    order.sort(function(a, b) { return a - b })
    var groups = []
    for (var j = 0; j < order.length; j++) groups.push({ workspace: order[j], apps: byWorkspace[order[j]] })
    return groups
  }

  implicitWidth: trigger.implicitWidth
  implicitHeight: trigger.implicitHeight

  // The file may not exist yet, and watchChanges can't watch a path into
  // being; reloading as the popup opens keeps the preview honest either way.
  onPopupOpenChanged: if (popupOpen) savedFile.reload()

  FileView {
    id: savedFile
    path: root.savedPath
    watchChanges: true
    printErrors: false
    onLoaded: root.savedEntries = root.parseEntries(text())
    onLoadFailed: root.savedEntries = []
    onFileChanged: reload()
  }

  BarIconButton {
    id: trigger
    anchors.fill: parent
    bar: root.bar
    text: ""
    tooltipText: root.hasSaved ? "Workspace layouts · " + root.summaryText : "Workspace layouts"
    onPressed: function(button) {
      if (root.popupOpen) {
        root.popupOpen = false
        root.confirmingClose = false
      } else {
        root.popupOpen = true
      }
    }
  }

  PopupCard {
    id: menuPopup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen && !root.confirmingClose
    contentWidth: menuPopup.fittedContentWidth(Style.space(268))
    contentHeight: menuPopup.fittedContentHeight(menuColumn.implicitHeight)

    Column {
      id: menuColumn
      anchors.fill: parent
      spacing: Style.space(6)

      Text {
        textFormat: Text.PlainText
        text: "Workspace layouts"
        color: root.bar.foreground
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.body
        font.bold: true
      }

      Text {
        textFormat: Text.PlainText
        width: parent.width
        text: root.summaryText
        color: Qt.darker(root.bar.foreground, 1.4)
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.caption
        font.italic: !root.hasSaved
        elide: Text.ElideRight
      }

      Item {
        width: parent.width
        height: root.hasSaved ? Style.space(4) : 0
      }

      Repeater {
        model: root.savedGroups

        delegate: Item {
          required property var modelData

          width: menuColumn.width
          height: Style.space(21)

          Rectangle {
            id: badge
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            width: Style.space(19)
            height: Style.space(17)
            radius: Math.max(2, Style.cornerRadius)
            color: Util.alpha(root.bar.foreground, 0.08)
            border.width: 1
            border.color: Util.alpha(root.bar.foreground, 0.18)

            Text {
              textFormat: Text.PlainText
              anchors.centerIn: parent
              text: modelData.workspace
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          Text {
            textFormat: Text.PlainText
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: badge.right
            anchors.leftMargin: Style.space(9)
            anchors.right: parent.right
            text: modelData.apps.join(" · ")
            color: Qt.darker(root.bar.foreground, 1.2)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }
        }
      }

      PanelSeparator {
        foreground: root.bar.foreground
      }

      Button {
        text: "Save Workspaces"
        iconText: "󰆓"
        leftAlign: true
        width: parent.width
        foreground: root.bar.foreground
        onClicked: {
          root.runScript("omarchy-workspace-layout-save")
          root.popupOpen = false
        }
      }

      Button {
        text: "Restore Workspaces"
        iconText: "󰁯"
        leftAlign: true
        width: parent.width
        foreground: root.bar.foreground
        enabled: root.hasSaved
        opacity: enabled ? 1.0 : 0.4
        onClicked: {
          root.runScript("omarchy-workspace-layout-restore")
          root.popupOpen = false
        }
      }

      PanelSeparator {
        foreground: root.bar.foreground
      }

      Button {
        text: "Close Workspaces"
        iconText: "󰅗"
        leftAlign: true
        width: parent.width
        foreground: Commons.Color.urgent
        onClicked: root.confirmingClose = true
      }
    }
  }

  PopupCard {
    id: confirmPopup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen && root.confirmingClose
    contentWidth: confirmPopup.fittedContentWidth(Style.space(268))
    contentHeight: confirmPopup.fittedContentHeight(confirmColumn.implicitHeight)

    Column {
      id: confirmColumn
      anchors.fill: parent
      spacing: Style.space(8)

      Row {
        spacing: Style.space(8)

        Text {
          textFormat: Text.PlainText
          anchors.verticalCenter: parent.verticalCenter
          text: "󰀪"
          color: Commons.Color.urgent
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.icon
        }

        Text {
          textFormat: Text.PlainText
          anchors.verticalCenter: parent.verticalCenter
          text: "Close every window?"
          color: root.bar.foreground
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
        }
      }

      Text {
        textFormat: Text.PlainText
        width: parent.width
        wrapMode: Text.WordWrap
        text: "Every window on your workspaces will be closed. This can't be undone."
        color: Qt.darker(root.bar.foreground, 1.4)
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      // A plain Item as the Column's direct child, so the Row's own
      // anchors.right positions it without fighting the Column
      // positioner (anchoring a Column child directly is unreliable).
      Item {
        width: parent.width
        height: buttonRow.implicitHeight

        Row {
          id: buttonRow
          anchors.right: parent.right
          spacing: Style.space(8)

          Button {
            text: "Cancel"
            foreground: root.bar.foreground
            onClicked: root.confirmingClose = false
          }

          Button {
            text: "Close"
            iconText: "󰅗"
            foreground: Commons.Color.urgent
            bordered: true
            onClicked: {
              root.confirmingClose = false
              root.popupOpen = false
              root.runScript("omarchy-workspace-layout-close")
            }
          }
        }
      }
    }
  }
}
