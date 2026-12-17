# BlueFerry for Omarchy

Read and reply to iMessage and SMS conversations from the Omarchy bar.
[BlueFerry](https://github.com/erikwb/blueferry) connects to your iPhone
over Bluetooth. You don’t need an app on the phone or a cloud relay.

<img src="preview.png" width="360" alt="BlueFerry showing iPhone battery, connection status and quick replies to two fictional conversations">

## Install

Use Omarchy Quattro 4.5 or 4.6 with Quickshell, Bluetooth and an iPhone.
Install matching versions of **blueferry-backend** and **blueferry-quickshell**
(0.8.0 or newer) from the [BlueFerry releases](https://github.com/erikwb/blueferry/releases/latest).
Follow the [Arch installation guide](https://github.com/erikwb/blueferry#install)
using the Quickshell client package. The widget can open the guide if the
packages are missing. It never downloads or installs them.

**Upgrading from the original listing?** Omarchy retired the old plugin ID.
Save any unsent drafts and run `omarchy plugin remove io.weirdware.blueferry`
before installing this version. Your BlueFerry pairing and messages stay in place.
Update any custom IPC shortcuts to use `io.github.erikwb.blueferry`.

Add the widget, review its code, then enable it on the right side of the bar.

```bash
omarchy plugin add https://github.com/erikwb/omarchy-blueferry.git
omarchy plugin enable io.github.erikwb.blueferry --section right
```

Click the phone icon and choose **Pair iPhone** to get started. If your phone
is already paired with BlueFerry, the widget picks it up automatically.

## Use the widget

- The bar shows a speech bubble when there are unread conversations. The count
  covers the first 50 conversations returned by BlueFerry. On vertical bars,
  hover over the icon to see the count.
- The popup shows up to five unread conversations. Click a name or preview
  to open that thread in the full client. **Open BlueFerry** takes you to
  the full inbox and settings.
- Type below a conversation and press **Enter** or click **Send**. From the
  panel, use **↑/↓** or **K/J** to move and **Enter** to start a reply.
  **Esc** leaves the editor and a second **Esc** closes the popup.
- A check means a Bluetooth service is connected. A dash means it’s unavailable.
  Battery appears when the phone reports a level. A tilde marks an estimate
  from the hands-free profile.

Group replies use saved members. If membership changes, review the group in
BlueFerry before replying. A failed send keeps your draft and never retries
automatically. Drafts live in memory until sent or the widget unloads.

## Data and permissions

Like other Omarchy plugins, the widget runs in the shell without a sandbox.
It checks for the local BlueFerry executables, reads pairing status and uses
`blueferry-quickshell-bridge` for connection details, conversation history
and sending replies. Names and message previews are visible in the popup.
The widget makes no direct network requests. Only choosing **Installation
guide** opens a website in your browser.

## Remove

```bash
omarchy plugin remove io.github.erikwb.blueferry
```

This removes the bar widget. The BlueFerry packages and data are managed
separately.

## Development

Run `omarchy plugin validate .` and `python -m pytest -q tests` with pytest
and PySide6 installed. The UI test also needs Quickshell, bubblewrap and
Omarchy’s shell files. Set `OMARCHY_SHELL` to the directory containing
`Commons` and `Ui` if it differs from `/usr/share/omarchy/shell`.

The test renders the real controls offscreen with a fake backend and saves
`artifacts/widget.png` in pytest’s temporary test directory. The screenshot
uses the MesloLGS Nerd Font Mono family and fictional messages.

Licensed under [GPL version 2 only](LICENSE).
