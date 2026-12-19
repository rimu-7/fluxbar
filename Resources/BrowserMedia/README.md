# Firefox media connection

This add-on shares playback metadata with Auvylet on this Mac through Firefox's Native Messaging API. It has no server, analytics, or network transport. Page access is used to find audio/video elements and their title, artist, artwork URL and playback position, and to execute playback controls you click in Auvylet. It does not record audio or read cookies.

1. Open **Auvylet → Media → Set up Firefox**. This installs the local host manifest and shows the bundled `firefox` folder.
2. In Firefox, open `about:debugging#/runtime/this-firefox`.
3. Choose **Load Temporary Add-on**, then select `firefox/manifest.json` in that folder.
4. Reload an already-open media page, then play its audio/video. Auvylet receives its playback state within a few seconds.

Firefox removes temporary add-ons when it restarts. A permanent release needs Mozilla add-on signing; this development package does not disable signature checks or change browser security settings.

The extension toolbar button pauses/resumes media sharing. A `!` badge means the native host needs setup or the app moved; use **Set up Firefox** again. The Native Messaging host allows only extension ID `auvylet-media@auvylet.local` and cannot execute arbitrary shell commands. Stale playback data expires automatically.

Only standard HTML audio/video exposed to permitted content scripts is supported. Browser internal pages, protected players and closed shadow DOM may not expose media. Next/previous are available on YouTube; play/pause and seeking work on ordinary seekable media. The add-on supports iframe players where Firefox permits content scripts.

Official references: [Firefox temporary add-on installation](https://extensionworkshop.com/documentation/develop/temporary-installation-in-firefox/) and [Native Messaging](https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/Native_messaging).
