pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root
  moduleName: "io.github.erikwb.blueferry"
  ipcTarget: moduleName
  manageIpc: false

  property bool componentsInstalled: false
  property bool configured: false
  property bool connected: false
  property var backendStatus: ({})
  property var threads: []
  property bool threadsLoaded: false
  property bool threadsFailed: false
  property string statusMessage: ""
  property bool statusMessageIsError: false
  property bool cursorActive: false
  property bool cursorFromMouse: false
  property int rowIndex: 0
  property int statusRequestId: 0
  property int threadsRequestId: 0
  property var replyControllers: ({})
  property Item activeReplyRow: null

  readonly property color foreground: Commons.Color.popups.text
  readonly property color dim: Qt.alpha(foreground, 0.76)
  readonly property color urgent: Commons.Color.urgent
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property string summary: !componentsInstalled ? "Not installed"
    : !configured ? "Setup required"
    : statusMessageIsError ? "Unavailable"
    : backendStatus.initializing === true ? "Starting"
    : connected ? "Connected" : "Reconnecting"
  readonly property string battery: {
    const level = backendStatus.phone_battery_level
    if (!connected || typeof level !== "number" || level < 0 || level > 100) return ""
    return (backendStatus.phone_battery_source === "hfp" ? "~" : "") + Math.round(level) + "%"
  }
  readonly property var unreadThreads: componentsInstalled && configured
    ? threads.filter(thread => threadIsUnread(thread)) : []
  readonly property var recentThreads: unreadThreads.slice(0, 5)
  readonly property string inboxHint: {
    if (!componentsInstalled) return "Install the BlueFerry backend and Quickshell client to connect your iPhone."
    if (!configured) return "Pair your iPhone over Bluetooth to read and reply to messages here."
    if (threadsFailed) return "Couldn’t load conversations. Open BlueFerry to check the connection."
    if (!connected || recentThreads.length) return ""
    return threadsLoaded ? "No recent unread conversations" : "Checking for messages…"
  }

  // Refresh row data without replacing the editors or their keyboard focus.
  onRecentThreadsChanged: syncUnreadRows()
  Component.onCompleted: syncUnreadRows()

  function syncUnreadRows() {
    if (!recentThreads || !unreadModel) return
    rowIndex = Math.min(rowIndex, recentThreads.length)
    if (activeReplyRow && !recentThreads.some(thread => thread.key === activeReplyRow.thread.key))
      closeReply()
    for (var index = 0; index < recentThreads.length; ++index) {
      var thread = recentThreads[index]
      var existing = index
      while (existing < unreadModel.count && unreadModel.get(existing).threadKey !== thread.key)
        existing++
      if (existing === unreadModel.count)
        unreadModel.insert(index, {threadKey: thread.key, thread: thread})
      else {
        if (existing !== index) unreadModel.move(existing, index, 1)
        unreadModel.setProperty(index, "thread", thread)
      }
    }
    if (unreadModel.count > recentThreads.length)
      unreadModel.remove(recentThreads.length, unreadModel.count - recentThreads.length)
    for (var key in replyControllers) {
      var controller = replyControllers[key]
      if (!controller.sending && controller.text === "" && controller.thread)
        controller.selectThread(controller.thread)
    }
  }

  function controllerFor(thread) {
    var key = "$" + thread.key
    if (!replyControllers[key]) {
      var controller = replyControllerComponent.createObject(root)
      controller.selectThread(thread)
      replyControllers[key] = controller
    }
    return replyControllers[key]
  }

  function requestStatus() {
    if (!componentsInstalled || statusRequestId !== 0) return
    statusRequestId = backendBridge.request("status", {})
  }

  function requestThreads() {
    if (!componentsInstalled || threadsRequestId !== 0) return
    threadsRequestId = backendBridge.request("threads", {limit: 50})
  }

  function refresh() {
    if (!installationProcess.running) installationProcess.running = true
    if (!componentsInstalled) return
    if (!configurationProcess.running) configurationProcess.running = true
    requestStatus()
    requestThreads()
  }

  function openClient(thread) {
    if (!componentsInstalled) {
      Qt.openUrlExternally("https://github.com/erikwb/blueferry#install")
      root.close()
      return
    }
    // Own app id so Hyprland shows the BlueFerry icon instead of Quickshell's.
    var args = ["env", "QS_APP_ID=io.weirdware.BlueFerry.Quickshell", "/usr/bin/blueferry-quickshell"]
    if (thread && thread.key)
      args = args.concat(["--thread", String(thread.key)])
    Quickshell.execDetached(args)
    root.close()
  }

  function openReply(thread) {
    for (var index = 0; index < unreadRows.count; ++index) {
      var row = unreadRows.itemAt(index)
      if (row.thread.key === thread.key) {
        row.focusEditor()
        return
      }
    }
  }

  function closeReply() {
    activeReplyRow = null
    keyCatcher.forceActiveFocus()
  }

  function scrollToRow(row) {
    var top = row.mapToItem(column, 0, 0).y
    var bottom = top + row.height
    var offset = Math.min(top, Math.max(viewport.contentY, bottom - viewport.height))
    viewport.contentY = Math.max(0, Math.min(offset, viewport.contentHeight - viewport.height))
  }

  function threadIsUnread(thread) {
    if (!thread) return false
    if (thread.unread === true) return true
    if (thread.unread === false) return false
    var messages = thread.messages || []
    for (var index = 0; index < messages.length; ++index) {
      if (!messages[index].outgoing && messages[index].read === false) return true
    }
    return false
  }

  function threadIsStarred(thread) {
    return !!(thread && thread.starred === true)
  }

  function preview(thread) {
    if (!thread || !thread.messages || thread.messages.length === 0) return "No messages"
    var message = thread.messages[thread.messages.length - 1]
    return (message.outgoing ? "You: " : "") + String(message.body || "")
  }

  function previewTimestamp(thread) {
    if (!thread || !thread.messages || thread.messages.length === 0) return ""
    var message = thread.messages[thread.messages.length - 1]
    return String(thread.inbox_timestamp || message.display_timestamp || "")
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onOpenedChanged: if (root.opened) {
    cursorActive = false
    rowIndex = 0
    if (!activeReplyRow) viewport.contentY = 0
    refresh()
    Qt.callLater(function() {
      if (activeReplyRow) activeReplyRow.focusEditor()
      else keyCatcher.forceActiveFocus()
    })
  }

  Process {
    id: installationProcess
    command: ["/usr/bin/sh", "-c",
      "test -x /usr/bin/blueferry && test -x /usr/bin/blueferry-quickshell && test -x /usr/bin/blueferry-quickshell-bridge && printf ready"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var wasInstalled = root.componentsInstalled
        root.componentsInstalled = String(text).trim() === "ready"
        if (root.componentsInstalled && !wasInstalled) Qt.callLater(root.refresh)
        if (!root.componentsInstalled && wasInstalled) {
          root.connected = false
          root.configured = false
          root.threads = []
          root.threadsLoaded = false
          root.threadsFailed = false
          root.statusRequestId = root.threadsRequestId = 0
        }
      }
    }
  }

  Process {
    id: configurationProcess
    command: ["/usr/bin/blueferry", "pairing-configuration-json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var status = JSON.parse(text)
          root.configured = status.configured === true
        } catch (error) { root.configured = false }
      }
    }
  }

  BackendBridge {
    id: backendBridge
    active: root.componentsInstalled
  }

  ListModel { id: unreadModel; dynamicRoles: true }

  // Controllers outlive unread-row delegates, retaining drafts and sends
  // even when another client marks a thread read or a refresh removes it.
  Component {
    id: replyControllerComponent
    ReplyController {
      bridge: backendBridge
      threads: root.threads
      connected: root.connected
    }
  }

  Connections {
    target: backendBridge

    function onResponse(method, requestId, resultJson) {
      if (method === "send_to_thread") {
        for (var key in root.replyControllers) {
          if (root.replyControllers[key].handleResponse(method, requestId)) {
            root.requestThreads()
            return
          }
        }
      }
      if (method === "status" && requestId === root.statusRequestId) {
        root.statusRequestId = 0
        var parsedStatus
        try {
          parsedStatus = JSON.parse(resultJson)
        } catch (error) {
          root.connected = false
          root.statusMessage = "BlueFerry status is temporarily unavailable"
          root.statusMessageIsError = true
          return
        }
        if (typeof parsedStatus !== "object" || parsedStatus === null
            || Array.isArray(parsedStatus)) {
          root.connected = false
          root.statusMessage = "BlueFerry status is temporarily unavailable"
          root.statusMessageIsError = true
          return
        }
        root.backendStatus = parsedStatus
        root.connected = parsedStatus.daemon === true && parsedStatus.map === true
        root.statusMessage = String(parsedStatus.connectivity_detail || "")
        root.statusMessageIsError = false
      } else if (method === "threads" && requestId === root.threadsRequestId) {
        root.threadsRequestId = 0
        try {
          var parsedThreads = JSON.parse(resultJson)
        } catch (error) { parsedThreads = null }
        root.threadsFailed = !Array.isArray(parsedThreads)
        root.threads = root.threadsFailed ? [] : parsedThreads
        root.threadsLoaded = true
      }
    }

    function onFailure(method, requestId, message) {
      for (var key in root.replyControllers)
        root.replyControllers[key].handleFailure(method, requestId, message)
      if (method === "status" || method === "") {
        if (method === "" || requestId === root.statusRequestId)
          root.statusRequestId = 0
        root.connected = false
        if (root.configured) {
          root.statusMessage = message || "Unable to contact BlueFerry"
          root.statusMessageIsError = true
        }
      }
      if (method === "threads" || method === "") {
        if (method === "" || requestId === root.threadsRequestId)
          root.threadsRequestId = 0
        root.threadsFailed = true
        root.threads = []
      }
    }

    function onEventReceived(name, _data) {
      if (name === "status-changed") root.requestStatus()
      else if (name === "history-changed") root.requestThreads()
    }
  }

  Timer {
    // The bridge pushes changes. Keep a slow fallback while healthy,
    // and detect setup or recovery more quickly when offline.
    interval: root.connected && root.configured && !root.threadsFailed ? 60000 : 5000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  IpcHandler {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): string { root.refresh(); return "ok" }
    function status(): string { return root.summary }
  }

  BarIconButton {
    id: button
    objectName: "barButton"
    anchors.fill: parent
    bar: root.bar
    text: root.unreadThreads.length ? "󰍩" : "󰏲"
    // Vertical bars only have room for the glyph. Quattro 4.5 needs
    // the label width included explicitly in the horizontal slot.
    labelText: !vertical && root.unreadThreads.length ? String(root.unreadThreads.length) : ""
    fixedWidth: vertical ? -1 : slotSize + (labelText ? countMetrics.advanceWidth + Style.space(6) : 0)
    TextMetrics {
      id: countMetrics
      font.family: button.fontFamily
      font.pixelSize: button.fontSize
      text: button.labelText
    }
    dimmed: !root.connected
    tooltipText: "BlueFerry · " + root.summary
      + (root.unreadThreads.length ? " · " + root.unreadThreads.length + " unread" : "")
    Accessible.name: tooltipText
    onPressed: root.toggle()
  }

  KeyboardPanel {
    id: panel
    objectName: "blueferryPopup"
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: root.activeReplyRow ? root.activeReplyRow.focusTarget : keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(360))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Style.space(500))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: root.activeReplyRow !== null && root.activeReplyRow.activeFocus
      onMoveRequested: function(_dx, dy) {
        root.cursorActive = true
        root.cursorFromMouse = false
        root.rowIndex = Math.max(0, Math.min(root.recentThreads.length, root.rowIndex + dy))
        root.scrollToRow(unreadRows.itemAt(root.rowIndex) || openRow)
      }
      onActivateRequested: {
        if (root.rowIndex < root.recentThreads.length)
          root.openReply(root.recentThreads[root.rowIndex])
        else
          root.openClient()
      }
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Flickable {
        id: viewport
        objectName: "viewport"
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: column
          width: parent.width
          spacing: Style.space(12)

          RowLayout {
            width: parent.width
            spacing: Style.space(10)

            Text {
              text: "󰏲"
              color: root.connected ? root.accent : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
            }

            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.space(2)

              Text {
                Layout.fillWidth: true
                text: "BlueFerry"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
                elide: Text.ElideRight
              }

              Text {
                Layout.fillWidth: true
                text: root.componentsInstalled ? "iPhone · " + root.summary : "Installation required"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }
            }

            Text {
              visible: root.battery !== ""
              text: "Battery " + root.battery
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
          }

          RowLayout {
            visible: root.configured && root.backendStatus.daemon === true && !root.statusMessageIsError
            width: parent.width
            spacing: Style.space(4)
            ServiceStatus { label: "Messages"; available: root.backendStatus.map === true }
            ServiceStatus {
              label: "Contacts"
              available: root.backendStatus.pbap === true
              horizontalAlignment: Text.AlignHCenter
            }
            ServiceStatus {
              label: "Notifications"
              available: root.backendStatus.ancs === true
              horizontalAlignment: Text.AlignRight
            }
          }

          Text {
            objectName: "connectionDetail"
            visible: root.configured && text !== "" && (!root.connected || root.statusMessageIsError)
            width: parent.width
            text: root.statusMessage
            textFormat: Text.PlainText
            color: root.statusMessageIsError ? root.urgent : root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.Wrap
          }

          PanelSeparator { foreground: root.foreground }

          Text {
            visible: text !== ""
            width: parent.width
            text: root.inboxHint
            textFormat: Text.PlainText
            color: root.threadsFailed && root.configured ? root.urgent : root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            wrapMode: Text.Wrap
          }

          Column {
            visible: root.recentThreads.length > 0
            width: parent.width
            spacing: Style.space(8)

            PanelSectionHeader {
              text: root.unreadThreads.length > root.recentThreads.length
                ? "UNREAD · 5 OF " + root.unreadThreads.length
                : "UNREAD · " + root.unreadThreads.length
              foreground: root.foreground
              color: root.dim
              fontFamily: root.fontFamily
              font.letterSpacing: 1
            }

            Repeater {
              id: unreadRows
              model: unreadModel
              RecentRow {
                required property int index
                width: parent.width
                cursorIndex: index
              }
            }
          }

          PanelSeparator {
            visible: root.recentThreads.length > 0
            foreground: root.foreground
          }

          CursorSurface {
            id: openRow
            objectName: "openRow"
            width: parent.width
            implicitHeight: openText.implicitHeight + Style.spacing.rowPaddingX
            hasCursor: root.cursorActive && root.rowIndex === root.recentThreads.length
            foreground: root.foreground

            Text {
              id: openText
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              text: !root.componentsInstalled ? "Installation guide  ↗"
                : root.configured ? "Open BlueFerry  →" : "Pair iPhone  →"
              elide: Text.ElideRight
              color: root.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: {
                root.cursorActive = true
                root.cursorFromMouse = true
                root.rowIndex = root.recentThreads.length
              }
              onExited: if (root.cursorFromMouse && root.rowIndex === root.recentThreads.length)
                root.cursorActive = false
              onClicked: root.openClient()
            }
          }
        }
      }
    }
  }

  component RecentRow: FocusScope {
    id: row
    required property var thread
    property int cursorIndex: 0
    readonly property Item focusTarget: inlineReply.focusTarget
    objectName: "threadRow:" + thread.key
    implicitHeight: content.implicitHeight
    onCursorIndexChanged: if (activeFocus) root.rowIndex = cursorIndex
    Keys.onEscapePressed: root.closeReply()
    onActiveFocusChanged: if (activeFocus) {
      root.activeReplyRow = row
      root.rowIndex = cursorIndex
      Qt.callLater(function() { root.scrollToRow(row) })
    }

    function focusEditor() {
      inlineReply.focusEditor()
      root.scrollToRow(row)
    }

    Column {
      id: content
      width: parent.width
      spacing: Style.space(2)

      CursorSurface {
        objectName: "threadHeader"
        width: parent.width
        implicitHeight: heading.implicitHeight + Style.space(10)
        hasCursor: root.cursorActive && root.rowIndex === row.cursorIndex
        foreground: root.foreground

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: {
            root.cursorActive = true
            root.cursorFromMouse = true
            root.rowIndex = row.cursorIndex
          }
          onExited: if (root.cursorFromMouse && root.rowIndex === row.cursorIndex)
            root.cursorActive = false
          onClicked: root.openClient(row.thread)
        }

        RowLayout {
          id: heading
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: Style.space(10)
          anchors.rightMargin: Style.space(10)
          spacing: Style.space(8)

          Rectangle {
            implicitWidth: Style.space(32)
            implicitHeight: implicitWidth
            radius: width / 2
            color: Qt.alpha(root.accent, 0.15)

            Text {
              anchors.centerIn: parent
              text: row.thread.is_group ? "󰡉"
                : Array.from(String(row.thread.name || "").trim().toUpperCase())[0] || "?"
              textFormat: Text.PlainText
              color: root.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.icon
              font.bold: true
            }
          }

          ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: Style.space(2)

            RowLayout {
              Layout.fillWidth: true
              spacing: Style.space(6)

              Text {
                visible: root.threadIsStarred(row.thread)
                text: "★"
                color: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                Accessible.name: "Starred"
              }

              Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: row.thread.name || "Unknown sender"
                textFormat: Text.PlainText
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
                maximumLineCount: 1
                elide: Text.ElideRight
              }

              Text {
                visible: text !== ""
                Layout.maximumWidth: heading.width * 0.4
                text: root.previewTimestamp(row.thread)
                textFormat: Text.PlainText
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                maximumLineCount: 1
                elide: Text.ElideRight
              }
            }

            Text {
              Layout.fillWidth: true
              Layout.minimumWidth: 0
              text: root.preview(row.thread)
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.Wrap
              maximumLineCount: 2
              elide: Text.ElideRight
            }
          }
        }
      }

      QuickReply {
        id: inlineReply
        objectName: "quickReply"
        x: Style.space(10)
        width: parent.width - Style.space(20)
        controller: root.controllerFor(row.thread)
        foreground: root.foreground
        urgent: root.urgent
        fontFamily: root.fontFamily
        onLeaveRequested: root.closeReply()
      }
    }
  }

  component ServiceStatus: Text {
    required property string label
    required property bool available
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    text: (available ? "✓ " : "– ") + label
    Accessible.name: label + (available ? " connected" : " unavailable")
    color: available ? root.foreground : root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.bodySmall
    elide: Text.ElideRight
  }
}
