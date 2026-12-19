# Media, system status and privacy indicators

The notch uses real playback metadata and kernel counters. It does not ship sample tracks or simulated CPU/RAM figures.

## Supported playback sources

Choose **Connect media apps** in the media panel. macOS then asks whether Auvylet can automate each running supported app. Access is managed in **System Settings → Privacy & Security → Automation**. Auvylet queries running apps only; it does not open players to poll them.

| Source | Metadata / artwork | Controls |
| --- | --- | --- |
| Spotify | Title, artist, artwork URL | Play/pause, next, previous, seek |
| Apple Music | Title, artist, artwork when available | Play/pause, next, previous, seek |
| VLC | Current item name; VLC icon when artwork is unavailable | Play/pause, next, previous, seek |
| Firefox | Metadata supplied by the explicitly installed Auvylet media add-on | Per-tab/frame play/pause, seeking; next/previous where the website exposes controls |
| Chrome, Safari, Arc | HTML audio/video and Media Session metadata in ordinary web pages, including YouTube, Vimeo and browser podcasts; image when supplied | Play/pause and seek; YouTube next button |

**Browser audio & video** is enabled by default when connecting media. Existing connected installations migrate the previous unchecked browser default once; subsequent choices persist.

Firefox needs the bundled browser add-on. Choose **Set up Firefox** to install the local native-host manifest and reveal the add-on's `manifest.json`. In Firefox open `about:debugging` → **This Firefox** → **Load Temporary Add-on**, then choose that manifest and allow its declared tab/media permissions. This developer installation lasts until Firefox restarts; a permanently installable Firefox release requires Mozilla signing. No security setting or signature requirement is disabled.

The add-on sends media state through Firefox native messaging to the bundled `auvylet-browser-host`. The host stores a small local snapshot in `~/Library/Application Support/FluxBar/BrowserMedia/firefox.json`. The app accepts fresh snapshots only (eight-second expiry), validates HTTP(S) URLs and separates each tab/frame. Controls are written atomically to `command.json` and checked against the originating tab/frame/URL before execution. Browser pages and media history are not sent to a server. Without the add-on the UI explicitly says setup is required, rather than showing an unexplained empty player.

Chrome, Safari and Arc can expose separate tabs after enabling **Allow JavaScript from Apple Events** in each browser's developer menu and granting Automation. Tab scanning prefers playing media, traverses accessible same-origin frames and keeps independent source targets. Cross-origin frames and proprietary players may not expose readable media.

Each detected source has its own slide. Use arrows, horizontal trackpad scrolling, swipe gestures or the source dots. Native app integrations poll every two seconds; progress interpolates between actual samples while playback is active. Paused sources remain available. The compact equalizer is a playback activity animation, not an audio waveform or a microphone recording. With Reduce Motion enabled, a static waveform replaces the animation.

Music artwork bytes remain in memory and are refreshed when the track changes. Spotify and browser artwork can be fetched over HTTPS from the image URL supplied by the source. Auvylet sends no playback history to a server.

## CPU and memory

CPU is the difference between successive host CPU counters, averaged across the system. Memory Used follows Activity Monitor's app-memory, wired and physical-compressor accounting, excluding purgeable pages and file cache. Values can differ slightly because Activity Monitor and Auvylet sample at different times. Memory uses 1,024-based GB, as Activity Monitor does for RAM. Battery data comes from Auvylet's existing battery service.

## Volume and brightness

Output-volume and mute changes on devices exposing the standard CoreAudio volume property show a short volume bar. HDMI and other fixed-volume output devices may not provide a software volume value.

Brightness hardware-key events show **Brightness increased** or **Brightness decreased**. This is a relative indication; Auvylet does not claim an exact brightness percentage. Changes made in System Settings are not observed. macOS may require Accessibility access to deliver global hardware-key events. Auvylet does not suppress the native macOS HUD.

## Camera and microphone guard

Camera use is read from AVFoundation's `isInUseByAnotherApplication` property. On macOS 14.2 and newer, microphone use and app attribution use CoreAudio process objects; older versions use the capture-device activity flag without app names. Virtual devices, helper processes and device-driver behavior can affect availability and naming. These indicators are supplementary; macOS's own privacy indicators remain authoritative.

Auvylet never opens an audio/video capture stream and never records microphone or camera data to implement these indicators. Sampling runs while Auvylet is awake and stops during system sleep.

## Verification boundaries

Automated tests cover player duration normalization, independent browser targets, Firefox extension snapshot expiry and frame identity, playing-element selection and interpolated progress bounds. Firefox requires explicit add-on installation before live playback can be verified. Playback controls, Automation consent, hardware HUD events and privacy indicators require hands-on verification with real supported apps and devices. A successful build is not a claim that every third-party app/version has been exercised.

Platform references: [Apple memory definitions](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac), [AVFoundation device-use flag](https://developer.apple.com/documentation/avfoundation/avcapturedevice/isinusebyanotherapplication), [CoreAudio process input state](https://developer.apple.com/documentation/coreaudio/kaudioprocesspropertyisrunninginput). VLC terms were checked against its installed scripting dictionary.
