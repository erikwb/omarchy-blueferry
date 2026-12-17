"""Run the Omarchy controls in a desktop-free Quickshell sandbox."""

import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
OMARCHY = Path(os.environ.get("OMARCHY_SHELL", "/usr/share/omarchy/shell"))


def test_reply_keyboard_and_draft_bindings(tmp_path):
    if not all(shutil.which(tool) for tool in ("bwrap", "quickshell")) or not OMARCHY.is_dir():
        pytest.skip("requires Omarchy, Quickshell, and bubblewrap")

    (tmp_path / "artifacts").mkdir()
    for directory in ("Commons", "Ui"):
        shutil.copytree(OMARCHY / directory, tmp_path / directory)
    # The offscreen platform has no layer-shell surfaces. Replace only that
    # window wrapper; the panel, input, buttons, and key dispatcher stay real.
    (tmp_path / "Ui/KeyboardPanel.qml").write_text('''import QtQuick
import qs.Commons as Commons
import qs.Commons
import qs.Ui

BorderSurface {
  id: card
  required property Item anchorItem
  required property QtObject bar
  property var owner
  property bool open: false
  property Item focusTarget
  property int contentWidth: 360
  property int contentHeight: 500
  y: 40
  width: contentWidth
  height: contentHeight
  padding: Style.spacing.popupPadding
  color: Commons.Color.popups.background
  borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.space(2))
  radius: Style.cornerRadius
  default property alias contentItem: holder.children
  property Item contentHolder: Item {
    id: holder
    parent: card
    x: card.contentLeftInset
    y: card.contentTopInset
    width: card.width - x - card.contentRightInset
    height: card.height - y - card.contentBottomInset
  }
  visible: open
  function fittedContentWidth(value) { return value }
  function fittedContentHeight(value, cap) { return Math.min(value + contentTopInset + contentBottomInset, cap) }
  onOpenChanged: if (open && focusTarget) Qt.callLater(function() { focusTarget.forceActiveFocus() })
}
''')
    for name in ("Panel.qml", "BackendBridge.qml", "ReplyController.qml", "QuickReply.qml"):
        shutil.copyfile(ROOT / name, tmp_path / name)
    (tmp_path / "blueferry-cli").write_text('#!/bin/sh\nprintf \'{"configured":true}\\n\'\n')
    (tmp_path / "blueferry-cli").chmod(0o755)
    (tmp_path / "client-helper").write_text('''#!/usr/bin/python
import json
import sys
from pathlib import Path
Path("/artifacts/client-args.json").write_text(json.dumps(sys.argv[1:]))
''')
    (tmp_path / "client-helper").chmod(0o755)
    (tmp_path / "bridge-helper").write_text('''#!/usr/bin/python
import json
import sys

for line in sys.stdin:
    request = json.loads(line)
    method = request["method"]
    if method == "status":
        result = {"daemon": True, "map": True, "pbap": True, "ancs": True,
                  "phone_battery_level": 84,
                  "connectivity_detail": "Messages and contacts are connected"}
    elif method == "threads":
        result = [{"key": "alice", "name": "Alice Morgan", "inbox_timestamp": "9:42 AM", "reply_ready": True,
                   "is_group": False, "unread": True, "starred": True,
                   "messages": [{"body": "By the ferry. See you in ten?", "outgoing": False}]},
                  {"key": "bob", "name": "Ben Rivera", "inbox_timestamp": "9:36 AM", "unread": True, "reply_ready": True,
                   "is_group": False, "messages": [{"body": "Coffee at the usual spot tomorrow?", "outgoing": False}]},
                  {"key": "charlie", "name": "Charlie", "unread": False, "messages": []}]
    elif method == "send_to_thread":
        assert request["args"] == {"thread_key": "alice", "body": "h",
                                   "confirm_group": False, "expected_group_token": ""}
        result = "fake-transfer"
    else:
        raise AssertionError("unexpected method: " + method)
    print(json.dumps({"method": method, "id": request["id"],
                      "ok": True, "result": result}), flush=True)
''')
    (tmp_path / "bridge-helper").chmod(0o755)
    (tmp_path / "shell.qml").write_text('''import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.Ui
import qs.Commons as Commons
import "." as Plugin

ShellRoot {
  id: root
  property var calls: []
  property int nextId: 1
  property int panelActivations: 0
  property int panelMoves: 0
  property int backCount: 0
  property var alice: ({key:"alice", name:"Alice", is_group:false, reply_ready:true,
    messages:[{body:"Ready when you are", outgoing:false}]})
  property var bob: ({key:"bob", name:"Bob", is_group:false, reply_ready:true, messages:[]})
  function request(method, args) {
    calls = calls.concat([{method:method, args:args}]); return nextId++
  }
  ReplyController {
    id: controller
    bridge: root
    connected: true
    threads: [root.alice, root.bob]
  }
  Window {
    id: window
    width: 400; height: 600; visible: true; color: "#101315"
    Component.onCompleted: {
      Commons.Style.fontFamily = "MesloLGS Nerd Font Mono"
      Commons.Color.background = "#1e1e2e"
      Commons.Color.foreground = "#cdd6f4"
      Commons.Color.accent = "#89b4fa"
    }
    Plugin.Panel {
      id: widget
      bar: QtObject {
        property bool vertical: false
        property bool foregroundAnimationEnabled: false
        property int barSize: 28
        property color barForeground: "#ffffff"
        property color urgent: "#ff0000"
        property string fontFamily: Commons.Style.font.family
        function hideTooltip(target) {}
        function showTooltip(target, text) {}
      }
    }
    PanelKeyCatcher {
      anchors.fill: parent
      blocked: controller.threadKey !== ""
      onActivateRequested: root.panelActivations++
      onMoveRequested: root.panelMoves++
      QuickReply {
        id: reply
        width: parent.width - 24
        x: 12; y: 12
        controller: controller
        onLeaveRequested: { root.backCount++; controller.back() }
      }
      TestCase {
        name: "QuickReply"
        when: true
        onCompletedChanged: if (completed)
          console.log("WIDGET_TEST_RESULTS", qtest_results.passCount, qtest_results.failCount)
        function init() {
          root.calls = []; root.panelActivations = 0; root.panelMoves = 0
          widget.close()
          reply.visible = true
          controller.sendRequestId = 0; controller.drafts = {}
          controller.selectThread(root.alice)
          window.requestActivate()
          reply.focusEditor()
          wait(100)
        }
        function cleanup() {
          if (qtest_results.failed) console.warn("WIDGET_FAILED", qtest_results.functionName)
        }
        function test_enter_sends_typed_text_without_panel_shortcuts() {
          keyClick(Qt.Key_J); keyClick(Qt.Key_K); keyClick(Qt.Key_L)
          keyClick(Qt.Key_Space); keyClick(Qt.Key_H)
          compare(controller.text, "jkl h")
          keyClick(Qt.Key_Return)
          compare(root.calls.length, 1)
          compare(root.calls[0].args.body, "jkl h")
          compare(root.calls[0].args.thread_key, "alice")
          compare(root.panelActivations, 0)
          compare(root.panelMoves, 0)
          controller.handleResponse("send_to_thread", controller.sendRequestId)
          compare(findChild(reply, "replyField").text, "")
        }
        function test_tab_send_button_and_space_send_once() {
          keyClick(Qt.Key_H)
          keyClick(Qt.Key_Tab)
          verify(findChild(reply, "sendButton").activeFocus)
          keyClick(Qt.Key_Space)
          compare(root.calls.length, 1)
          keyClick(Qt.Key_Return)
          compare(root.calls.length, 1)
          compare(root.panelActivations, 0)
        }
        function test_escape_keeps_the_draft() {
          keyClick(Qt.Key_H)
          var before = root.backCount
          keyClick(Qt.Key_Escape)
          compare(root.backCount, before + 1)
          compare(controller.threadKey, "")
          controller.selectThread(root.alice)
          compare(findChild(reply, "replyField").text, "h")
        }
        function test_switching_threads_restores_each_input() {
          keyClick(Qt.Key_A)
          controller.selectThread(root.bob)
          compare(findChild(reply, "replyField").text, "")
          keyClick(Qt.Key_B)
          controller.selectThread(root.alice)
          compare(findChild(reply, "replyField").text, "a")
          controller.selectThread(root.bob)
          compare(findChild(reply, "replyField").text, "b")
        }
        function test_disconnected_enter_retains_draft() {
          keyClick(Qt.Key_H)
          controller.connected = false
          keyClick(Qt.Key_Return)
          compare(root.calls.length, 0)
          compare(findChild(reply, "replyField").text, "h")
          controller.connected = true
        }
        function test_panel_dispatches_reply_and_handles_success() {
          tryCompare(widget, "connected", true)
          compare(widget.statusMessage, "Messages and contacts are connected")
          compare(widget.statusMessageIsError, false)
          tryCompare(widget, "configured", true)
          tryCompare(widget, "threadsRequestId", 0)
          compare(widget.recentThreads.length, 2)
          verify(widget.threadIsStarred(widget.recentThreads[0]))
          reply.visible = false
          widget.open()
          wait(100)
          var row = findChild(widget, "threadRow:alice")
          var inlineReply = findChild(row, "quickReply")
          verify(inlineReply !== null)
          compare(inlineReply.controller.threadKey, "alice")
          var field = findChild(inlineReply, "replyField")
          verify(field.visible)
          mouseClick(field, field.width / 2, field.height / 2)
          tryCompare(field, "activeFocus", true)
          keyClick(Qt.Key_H)
          compare(inlineReply.controller.text, "h")
          keyClick(Qt.Key_Return)
          tryCompare(inlineReply.controller, "notice", "Sent")
          compare(inlineReply.controller.text, "")
          inlineReply.controller.edit("See you soon!")
          widget.close()
          widget.open()
          tryCompare(field, "activeFocus", true)
          compare(field.text, "See you soon!")
          wait(100)
          var popup = findChild(widget, "blueferryPopup")
          verify(popup.visible)
          var saved = false
          popup.grabToImage(function(result) {
            saved = result.saveToFile("/artifacts/widget.png")
          })
          tryVerify(() => saved)
          var header = findChild(row, "threadHeader")
          mouseClick(header, header.width / 2, header.height / 2)
          compare(widget.opened, false)
          widget.open()
          tryCompare(field, "activeFocus", true)
          compare(field.text, "See you soon!")
          keyClick(Qt.Key_Escape)
          verify(!field.activeFocus)
          compare(field.text, "See you soon!")
          keyClick(Qt.Key_Escape)
          compare(widget.opened, false)
          widget.close()
          reply.visible = true
        }
        function test_panel_inbox_and_status() {
          reply.visible = false
          widget.open()
          wait(100)
          tryCompare(widget, "connected", true)
          tryCompare(widget, "threadsRequestId", 0)
          compare(widget.battery, "84%")
          var button = findChild(widget, "barButton")
          compare(button.labelText, "2")
          widget.bar.vertical = true
          compare(button.labelText, "")
          compare(button.implicitWidth, widget.bar.barSize)
          verify(button.tooltipText.includes("2 unread"))
          widget.bar.vertical = false
          compare(widget.foreground, Commons.Color.foreground)
          var original = Commons.Color.foreground
          Commons.Color.foreground = "#24273a"
          compare(widget.foreground, Commons.Color.foreground)
          Commons.Color.foreground = original
          var detail = findChild(widget, "connectionDetail")
          verify(!detail.visible)
          widget.connected = false
          widget.statusMessage = "<b>Reconnect</b>"
          verify(detail.visible)
          compare(detail.textFormat, Text.PlainText)
          compare(detail.text, "<b>Reconnect</b>")
          compare(widget.battery, "")
          widget.threads = []
          compare(widget.inboxHint, "")
          widget.connected = true
          compare(widget.inboxHint, "No recent unread conversations")
          compare(button.labelText, "")
          widget.threadsFailed = true
          verify(widget.inboxHint.includes("Couldn’t load"))
          widget.threadsFailed = false
          widget.configured = false
          verify(widget.inboxHint.includes("Pair"))
          widget.componentsInstalled = false
          verify(widget.inboxHint.includes("Install"))
          widget.close()
          widget.refresh()
          tryCompare(widget, "configured", true)
          tryCompare(widget, "connected", true)
        }
        function test_panel_keyboard_scrolls_to_selection() {
          reply.visible = false
          widget.open()
          wait(100)
          tryCompare(widget, "threadsRequestId", 0)
          var threads = []
          for (var i = 0; i < 7; i++) {
            threads.push({ key: "long" + i, unread: true, name: "Long name ".repeat(20),
              reply_ready: true, messages: [{body: "Long message ".repeat(100)}] })
          }
          widget.threads = threads
          wait(100)
          compare(widget.recentThreads.length, 5)
          compare(findChild(widget, "barButton").labelText, "7")
          var viewport = findChild(widget, "viewport")
          verify(viewport.contentHeight > viewport.height)
          for (var j = 0; j < 5; j++) keyClick(Qt.Key_Down)
          compare(widget.rowIndex, 5)
          var footer = findChild(widget, "openRow")
          verify(footer.mapToItem(viewport, 0, footer.height).y <= viewport.height + 1)
          keyClick(Qt.Key_Up)
          keyClick(Qt.Key_Return)
          var lastRow = findChild(widget, "threadRow:long4")
          tryCompare(findChild(lastRow, "replyField"), "activeFocus", true)
          verify(lastRow.mapToItem(viewport, 0, lastRow.height).y <= viewport.height + 1)
          keyClick(Qt.Key_Escape)
          widget.close()
        }
        function test_panel_refresh_keeps_editors_drafts_and_focus() {
          reply.visible = false
          widget.open()
          wait(100)
          tryCompare(widget, "threadsRequestId", 0)
          var alice = widget.threads[0]
          var bob = widget.threads[1]
          var aliceRow = findChild(widget, "threadRow:alice")
          var aliceReply = findChild(aliceRow, "quickReply")
          var aliceField = findChild(aliceRow, "replyField")
          var bobReply = findChild(findChild(widget, "threadRow:bob"), "quickReply")
          var bobField = findChild(bobReply, "replyField")
          verify(aliceReply.controller !== bobReply.controller)
          aliceReply.controller.edit("Alice draft")
          bobReply.controller.edit("Bob draft")
          mouseClick(aliceField, aliceField.width / 2, aliceField.height / 2)
          aliceField.cursorPosition = 3
          widget.threads = [Object.assign({}, bob), Object.assign({}, alice)]
          wait(20)
          compare(findChild(widget, "threadRow:alice"), aliceRow)
          compare(findChild(aliceRow, "replyField"), aliceField)
          verify(aliceField.activeFocus)
          compare(widget.rowIndex, 1)
          compare(aliceField.cursorPosition, 3)
          compare(aliceField.text, "Alice draft")
          compare(bobField.text, "Bob draft")
          var savedController = aliceReply.controller
          widget.threads = [bob]
          wait(20)
          verify(findChild(widget, "threadRow:alice") === null)
          compare(widget.activeReplyRow, null)
          widget.threads = [bob, alice]
          wait(20)
          var restored = findChild(findChild(widget, "threadRow:alice"), "quickReply")
          compare(restored.controller, savedController)
          compare(findChild(restored, "replyField").text, "Alice draft")
          widget.close()
          reply.visible = true
        }
        function test_panel_send_finishes_after_its_row_disappears() {
          reply.visible = false
          widget.open()
          wait(100)
          tryCompare(widget, "threadsRequestId", 0)
          var row = findChild(widget, "threadRow:alice")
          var savedController = findChild(row, "quickReply").controller
          savedController.edit("h")
          verify(savedController.send())
          widget.threads = []
          tryCompare(savedController, "notice", "Sent")
          compare(savedController.text, "")
          compare(savedController.sendRequestId, 0)
          widget.close()
          reply.visible = true
        }
        function test_layout_keeps_input_and_send_button_inside_panel() {
          var field = findChild(reply, "replyField")
          var button = findChild(reply, "sendButton")
          verify(field.width > 150)
          verify(field.height >= 20)
          verify(reply.height >= reply.implicitHeight)
          verify(button.mapToItem(reply, button.width, 0).x <= reply.width)
          verify(field.mapToItem(reply, 0, field.height).y <= reply.height)
        }
      }
    }
  }
}
''')
    # Only system libraries, fonts, and the fake test config are visible. No
    # home directory, desktop sockets, real bridge, or network is reachable.
    command = [
        "bwrap", "--unshare-all", "--die-with-parent",
        "--ro-bind", "/usr", "/usr", "--ro-bind", "/etc", "/etc",
        "--symlink", "usr/bin", "/bin", "--symlink", "usr/lib", "/lib",
        "--symlink", "usr/lib", "/lib64", "--proc", "/proc", "--dev", "/dev",
        "--tmpfs", "/tmp", "--dir", "/run", "--dir", "/home/test",
        "--ro-bind", str(tmp_path), "/config",
        "--bind", str(tmp_path / "artifacts"), "/artifacts",
        "--tmpfs", "/usr/bin",
        "--ro-bind", "/usr/bin/sh", "/usr/bin/sh",
        "--ro-bind", "/usr/bin/python", "/usr/bin/python",
        "--ro-bind", shutil.which("quickshell"), "/usr/bin/quickshell",
        "--ro-bind", str(tmp_path / "blueferry-cli"), "/usr/bin/blueferry",
        "--ro-bind", str(tmp_path / "client-helper"), "/usr/bin/blueferry-quickshell",
        "--ro-bind", str(tmp_path / "bridge-helper"), "/usr/bin/blueferry-quickshell-bridge",
        "--setenv", "HOME", "/home/test",
        "--setenv", "XDG_RUNTIME_DIR", "/run",
        "--setenv", "XDG_CONFIG_HOME", "/home/test/.config",
        "--setenv", "XDG_STATE_HOME", "/home/test/.local/state",
        "--setenv", "XDG_CACHE_HOME", "/home/test/.cache",
        "--setenv", "DBUS_SESSION_BUS_ADDRESS", "unix:path=/run/no-bus",
        "--setenv", "DBUS_SYSTEM_BUS_ADDRESS", "unix:path=/run/no-bus",
        "--setenv", "QT_QPA_PLATFORM", "offscreen",
        "--setenv", "QT_SCALE_FACTOR", "2",
        "--setenv", "QT_QUICK_BACKEND", "software",
        "--unsetenv", "QT_QPA_PLATFORMTHEME", "--unsetenv", "QT_STYLE_OVERRIDE",
        "--unsetenv", "WAYLAND_DISPLAY", "--unsetenv", "DISPLAY",
        "--unsetenv", "HYPRLAND_INSTANCE_SIGNATURE",
        "--chdir", "/config", "quickshell", "--path", "/config/shell.qml",
    ]
    result = subprocess.run(command, text=True, capture_output=True, timeout=30, check=False)
    output = result.stdout + result.stderr
    assert result.returncode == 0, output
    assert "WIDGET_TEST_RESULTS 12 0" in output, output
    assert "FAIL!" not in output, output
    assert "ReferenceError" not in output, output
    assert "TypeError" not in output, output
    assert json.loads((tmp_path / "artifacts/client-args.json").read_text()) == [
        "--thread", "alice",
    ]
