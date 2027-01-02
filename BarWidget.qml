import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// A bar icon that opens a small popup menu: save the current window/workspace
// layout, restore a previously saved one, bulk-close every window, and the
// actions of Omarchy's own System menu. Closing and every system action ask
// for confirmation first.
//
// The popup also previews what's on disk — which workspaces were saved and
// what runs on each. Restore then lists the exact commands it would run, and
// runs nothing until they're approved.
//
// The action list, the restore review and the confirm view are separate
// PopupCards (only one open at a time), not one PopupCard resized in place
// between them — matching how Tray.qml's manage/menu popups are split, and avoiding
// resizing an already-open popup window.
BarWidget {
  id: root
  moduleName: "io.github.pathogen-dev.workspace-layouts"

  property bool popupOpen: false
  property bool confirming: false
  // The action being confirmed. Kept after the popup closes, so its text
  // doesn't vanish while the card fades out.
  property var pendingAction: closeAction
  property bool reviewingRestore: false

  // What `restore --plan` last printed: {digest, total, windows}, {error}, or
  // null while it runs.
  property var plan: null
  readonly property var planWindows: plan && Array.isArray(plan.windows) ? plan.windows : []
  readonly property string planText: !plan ? "Checking what's open…"
    : plan.error ? String(plan.error)
    : planWindows.length === 0 ? "Everything is already open."
    : "These commands will be run:"

  // Off unless switched on: whether Restore also reruns what was running in
  // terminals, which could be anything.
  property bool withPrograms: false
  property var savedEntries: []

  readonly property var closeAction: ({
    id: "close", label: "Close Workspaces", icon: "󰅗", urgent: true,
    title: "Close every window?", button: "Close",
    body: "Every window on your workspaces will be closed. This can't be undone."
  })

  // Omarchy's System menu, without About and Snapshots: the same commands and
  // icons as its omarchy-menu.jsonc.
  readonly property var systemActions: [
    { id: "screensaver", label: "Screensaver", icon: "󱄄", urgent: false, command: "omarchy-launch-screensaver force",
      title: "Start the screensaver?", body: "It covers every display until you use the computer again.", button: "Start" },
    { id: "lock", label: "Lock", icon: "", urgent: false, command: "omarchy-system-lock",
      title: "Lock the computer?", body: "Your apps stay open. You'll need to unlock it to carry on.", button: "Lock" },
    { id: "suspend", label: "Suspend", icon: "󰒲", urgent: false, command: "systemctl suspend",
      title: "Suspend the computer?", body: "Your apps stay open, and it sleeps until you wake it.", button: "Suspend" },
    { id: "hibernate", label: "Hibernate", icon: "󰤁", urgent: false, command: "systemctl hibernate",
      title: "Hibernate the computer?", body: "Your apps are saved to disk, and it turns off until you start it again.", button: "Hibernate" },
    { id: "logout", label: "Logout", icon: "󰍃", urgent: true, command: "omarchy-system logout",
      title: "Log out?", body: "Every app will be closed. Unsaved work may be lost.", button: "Log out" },
    { id: "reboot", label: "Reboot", icon: "󰜉", urgent: true, command: "omarchy-system reboot",
      title: "Reboot the computer?", body: "Every app will be closed. Unsaved work may be lost.", button: "Reboot" },
    { id: "firmware", label: "Reboot to BIOS", icon: "󰘚", urgent: true, command: "omarchy-system firmware",
      title: "Reboot to the BIOS?", body: "Every app will be closed, and the computer restarts into its firmware setup. Unsaved work may be lost.", button: "Reboot" },
    { id: "shutdown", label: "Shutdown", icon: "󰐥", urgent: true, command: "omarchy-system shutdown",
      title: "Shut down the computer?", body: "Every app will be closed. Unsaved work may be lost.", button: "Shut down" }
  ]

  // Those not every machine can do, shown once availabilityProcess has printed
  // their id. The conditions are the System menu's own.
  readonly property var conditionalActions: ["suspend", "hibernate", "firmware"]
  property var availableActions: []
  readonly property var shownSystemActions: systemActions.filter(function(action) {
    return conditionalActions.indexOf(action.id) === -1 || availableActions.indexOf(action.id) !== -1
  })

  // The scripts ship inside the plugin, so they always match this version of it.
  readonly property string binDir: decodeURIComponent(String(Qt.resolvedUrl("bin")).replace(/^file:\/\//, ""))
  readonly property string savedPath: Quickshell.env("HOME") + "/.local/state/omarchy/workspace-layouts/saved.json"
  readonly property string preferencesPath: Quickshell.env("HOME") + "/.local/state/omarchy/workspace-layouts/preferences.json"
  readonly property var savedGroups: buildGroups(savedEntries)
  readonly property bool hasSaved: savedEntries.length > 0
  readonly property string summaryText: hasSaved
    ? plural(savedEntries.length, "window") + " across " + plural(savedGroups.length, "workspace")
    : "No layout saved yet"

  // PopupCard's "owner" contract: outside-click dismissal routes here.
  function close() {
    popupOpen = false
    confirming = false
    reviewingRestore = false
  }

  function confirm(action) {
    pendingAction = action
    confirming = true
  }

  function runPending() {
    var action = pendingAction
    close()
    if (action.id === "close") runScript("omarchy-workspace-layout-close")
    else root.bar.run(action.command)
  }

  function runScript(name, args) {
    var words = [binDir + "/" + name].concat(args || [])
    root.bar.run(words.map(function(word) { return "'" + String(word).replace(/'/g, "'\\''") + "'" }).join(" "))
  }

  function programArgs() {
    return withPrograms ? ["--with-programs"] : []
  }

  function reviewRestore() {
    plan = null
    reviewingRestore = true
    planProcess.running = false
    planProcess.command = [binDir + "/omarchy-workspace-layout-restore", "--plan"].concat(programArgs())
    planProcess.running = true
  }

  function setWithPrograms(enabled) {
    withPrograms = enabled
    preferencesFile.setText(JSON.stringify({ reopenTerminalPrograms: enabled }) + "\n")
    reviewRestore()
  }

  function parsePlan(raw) {
    try {
      var data = JSON.parse(raw)
      if (data && (data.error || (data.digest && Array.isArray(data.windows)))) return data
    } catch (e) {}
    return { error: "Couldn't read the saved layout." }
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
  onPopupOpenChanged: {
    if (!popupOpen) return
    savedFile.reload()
    availabilityProcess.running = true
  }

  // Also checked up front, so the menu opens at its full height.
  Component.onCompleted: availabilityProcess.running = true

  FileView {
    id: savedFile
    path: root.savedPath
    watchChanges: true
    printErrors: false
    onLoaded: root.savedEntries = root.parseEntries(text())
    onLoadFailed: root.savedEntries = []
    onFileChanged: reload()
  }

  FileView {
    id: preferencesFile
    path: root.preferencesPath
    printErrors: false
    atomicWrites: true
    onLoaded: {
      try {
        root.withPrograms = JSON.parse(text()).reopenTerminalPrograms === true
      } catch (e) {
        root.withPrograms = false
      }
    }
  }

  Process {
    id: availabilityProcess
    command: ["bash", "-lc", [
      "if ! omarchy-sleep-disabled; then",
      "  omarchy-toggle-enabled suspend-off || echo suspend",
      "  omarchy-hibernation-available && echo hibernate",
      "fi",
      "[[ -d /sys/firmware/efi ]] && echo firmware"
    ].join("\n")]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.availableActions = text.trim().split("\n")
    }
  }

  Process {
    id: planProcess
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (root.reviewingRestore) root.plan = root.parsePlan(text)
    }
  }

  BarIconButton {
    id: trigger
    anchors.fill: parent
    bar: root.bar
    text: ""
    tooltipText: root.hasSaved ? "Workspace layouts · " + root.summaryText : "Workspace layouts"
    onPressed: function(button) {
      if (root.popupOpen) {
        root.close()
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
    open: root.popupOpen && !root.confirming && !root.reviewingRestore
    contentWidth: menuPopup.fittedContentWidth(Style.space(268))
    contentHeight: menuPopup.fittedContentHeight(menuColumn.implicitHeight)

    // Scrolls on a screen too short for the whole menu.
    Flickable {
      id: menuScroll
      anchors.fill: parent
      contentWidth: width
      contentHeight: menuColumn.implicitHeight
      interactive: contentHeight > height
      clip: interactive
      boundsBehavior: Flickable.StopAtBounds

      Column {
        id: menuColumn
        width: menuScroll.width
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
          onClicked: root.reviewRestore()
        }

        PanelSeparator {
          foreground: root.bar.foreground
        }

        Button {
          text: root.closeAction.label
          iconText: root.closeAction.icon
          leftAlign: true
          width: parent.width
          foreground: Commons.Color.urgent
          onClicked: root.confirm(root.closeAction)
        }

        PanelSeparator {
          foreground: root.bar.foreground
        }

        Repeater {
          model: root.shownSystemActions

          delegate: Button {
            required property var modelData

            text: modelData.label
            iconText: modelData.icon
            leftAlign: true
            width: menuColumn.width
            foreground: root.bar.foreground
            onClicked: root.confirm(modelData)
          }
        }
      }
    }
  }

  PopupCard {
    id: reviewPopup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen && root.reviewingRestore
    contentWidth: reviewPopup.fittedContentWidth(Style.space(440))
    contentHeight: reviewPopup.fittedContentHeight(reviewColumn.implicitHeight)

    Column {
      id: reviewColumn
      anchors.fill: parent
      spacing: Style.space(8)

      Text {
        textFormat: Text.PlainText
        text: "Restore workspaces"
        color: root.bar.foreground
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.body
        font.bold: true
      }

      Text {
        textFormat: Text.PlainText
        width: parent.width
        wrapMode: Text.WordWrap
        text: root.planText
        color: root.plan && root.plan.error ? Commons.Color.urgent : Qt.darker(root.bar.foreground, 1.4)
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      // Every command in full, scrolling when there's more than fits.
      Flickable {
        id: commandList
        width: parent.width
        height: Math.min(contentHeight, Style.space(260))
        visible: root.planWindows.length > 0
        contentWidth: width
        contentHeight: commandColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: commandColumn
          width: commandList.width
          spacing: Style.space(6)

          Repeater {
            model: root.planWindows

            delegate: Row {
              id: commandRow
              required property var modelData
              width: commandColumn.width
              spacing: Style.space(9)

              Text {
                id: commandWorkspace
                textFormat: Text.PlainText
                text: String(commandRow.modelData.workspace)
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: true
              }

              Text {
                textFormat: Text.PlainText
                width: commandRow.width - commandWorkspace.width - commandRow.spacing
                wrapMode: Text.WrapAnywhere
                text: String(commandRow.modelData.command)
                color: Qt.darker(root.bar.foreground, 1.2)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.bodySmall
              }
            }
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        visible: commandList.visible && commandList.contentHeight > commandList.height
        text: "Scroll to see every command"
        color: Qt.darker(root.bar.foreground, 1.4)
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.caption
        font.italic: true
      }

      Toggle {
        width: parent.width
        label: "Reopen terminal programs"
        description: "Run what was running in each terminal again"
        checked: root.withPrograms
        foreground: root.bar.foreground
        fontFamily: root.bar.fontFamily
        titleSize: Style.font.body
        onClicked: root.setWithPrograms(!root.withPrograms)
      }

      Item {
        width: parent.width
        height: reviewButtons.implicitHeight

        Row {
          id: reviewButtons
          anchors.right: parent.right
          spacing: Style.space(8)

          Button {
            text: "Cancel"
            foreground: root.bar.foreground
            onClicked: root.reviewingRestore = false
          }

          Button {
            text: "Open"
            iconText: "󰁯"
            foreground: root.bar.foreground
            bordered: true
            enabled: root.planWindows.length > 0
            opacity: enabled ? 1.0 : 0.4
            onClicked: {
              // The digest ties this to the commands listed above: if they
              // would differ by now, the script opens nothing.
              root.runScript("omarchy-workspace-layout-restore", ["--approved", root.plan.digest].concat(root.programArgs()))
              root.close()
            }
          }
        }
      }
    }
  }

  PopupCard {
    id: confirmPopup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen && root.confirming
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
          text: root.pendingAction.urgent ? "󰀪" : root.pendingAction.icon
          color: root.pendingAction.urgent ? Commons.Color.urgent : root.bar.foreground
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.icon
        }

        Text {
          textFormat: Text.PlainText
          anchors.verticalCenter: parent.verticalCenter
          text: root.pendingAction.title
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
        text: root.pendingAction.body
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
            onClicked: root.confirming = false
          }

          Button {
            text: root.pendingAction.button
            iconText: root.pendingAction.icon
            foreground: root.pendingAction.urgent ? Commons.Color.urgent : root.bar.foreground
            bordered: true
            onClicked: root.runPending()
          }
        }
      }
    }
  }
}
