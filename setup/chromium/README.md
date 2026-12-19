# Chrome, Brave, Edge, Arc, Vivaldi & Opera Setup

Auvylet automatically registers its Chromium native messaging host (`com.auvylet.media`) for installed Chromium browsers on launch, matched to the extension's fixed ID (`pjalkfhoheepiahooflfbepcecgkpijf`).

## Load Manually from This Repository

An unpacked copy of the extension is included directly in [`setup/chromium/extension/`](extension/).

1. Open `chrome://extensions` (or `brave://extensions`, `edge://extensions`, `arc://extensions`, `vivaldi://extensions`) and turn on **Developer mode** in the top right.

   <img src="1.jpeg" width="680" alt="Open chrome://extensions and turn on Developer mode">

2. Click **Load unpacked**.

   <img src="2.jpeg" width="680" alt="Click Load unpacked">

3. Select `setup/chromium/extension` (or unzip `auvylet-chromium-extension.zip` from [Releases](https://github.com/rimu-7/fluxbar/releases) and select that folder).

   <img src="3.jpeg" width="680" alt="Select the unpacked extension folder">

4. Play any audio or video in your browser — Auvylet will show the title, thumbnail, seek bar, and playback controls in the notch.
