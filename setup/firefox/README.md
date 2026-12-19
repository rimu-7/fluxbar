# Firefox & Zen Browser Setup

Auvylet automatically registers its local native messaging host (`com.auvylet.media`) on launch.

## Load the Extension

1. Download `auvylet-firefox-extension.zip` (or `.xpi`) from [Releases](https://github.com/rimu-7/fluxbar/releases) and unzip it, or use `Resources/BrowserMedia/firefox/` from a source checkout.
2. Open [`about:debugging#/runtime/this-firefox`](about:debugging#/runtime/this-firefox) in Firefox or Zen.

   <img src="1.jpeg" width="680" alt="Open about:debugging#/runtime/this-firefox in Firefox">

3. Click **Load Temporary Add-on...**.

   <img src="2.jpeg" width="680" alt="Click Load Temporary Add-on">

4. Select `manifest.json` from the extension folder and click **Open**.

   <img src="3.jpeg" width="680" alt="Select manifest.json and click Open">

5. Play any video or audio (YouTube, Spotify Web, SoundCloud, etc.) — Auvylet will display the title, thumbnail, seek bar, and controls in the notch.

## Publishing to Firefox Add-ons (AMO)

- Extension source lives in `Resources/BrowserMedia/firefox/`.
- Update `browser_specific_settings.gecko.id` in `manifest.json` if needed for your AMO listing.
- Run `bash scripts/package-extensions.sh` to build `dist/auvylet-firefox-extension.xpi` and `dist/auvylet-firefox-extension.zip` along with `.sha256` checksums.
