"use strict";

(() => {
  let preferredMedia;
  function media() {
    const items = [...document.querySelectorAll("video,audio")]
      .filter(item => item.currentSrc || item.readyState > 0)
      .sort((a, b) => Number(!b.paused && !b.ended) - Number(!a.paused && !a.ended)
        || (Number.isFinite(b.duration) ? b.duration : 0) - (Number.isFinite(a.duration) ? a.duration : 0));
    preferredMedia = items.find(item => !item.paused && !item.ended)
      || (items.includes(preferredMedia) ? preferredMedia : items[0]);
    return preferredMedia;
  }

  function clickControl(selectors) {
    for (const selector of selectors) {
      const el = document.querySelector(selector);
      if (el) { el.click(); return true; }
    }
    return false;
  }

  function resolveArtwork(item, metadata) {
    const artworks = metadata?.artwork || [];
    for (let i = artworks.length - 1; i >= 0; i--) {
      if (/^https:\/\//.test(artworks[i]?.src || "")) return artworks[i].src;
    }
    try {
      const u = new URL(location.href);
      if (u.hostname === "youtu.be" && u.pathname.length > 1) {
        return `https://i.ytimg.com/vi/${u.pathname.slice(1).split("/")[0]}/hqdefault.jpg`;
      }
      if (u.hostname.endsWith("youtube.com") || u.hostname.endsWith("youtube-nocookie.com")) {
        const vid = u.searchParams.get("v") || u.pathname.match(/^\/(?:shorts|embed|live)\/([^/?]+)/)?.[1];
        if (vid) return `https://i.ytimg.com/vi/${vid}/hqdefault.jpg`;
      }
    } catch {}
    const og = document.querySelector("meta[property='og:image'], meta[name='twitter:image']")?.getAttribute("content");
    if (og && /^https:\/\//.test(og)) return og;
    if (item?.poster && /^https:\/\//.test(item.poster)) return item.poster;
    return "";
  }

  function publish() {
    const item = media();
    const metadata = navigator.mediaSession?.metadata;
    const session = item ? {
      title: String(metadata?.title || document.title || "Browser media").slice(0, 1024),
      artist: String(metadata?.artist || location.hostname).slice(0, 512),
      art: String(resolveArtwork(item, metadata)).slice(0, 8192),
      frameURL: location.href,
      duration: Number.isFinite(item.duration) ? Math.max(0, item.duration) : 0,
      position: Number.isFinite(item.currentTime) ? Math.max(0, item.currentTime) : 0,
      playing: !item.paused && !item.ended
    } : null;
    chrome.runtime.sendMessage({ type: "auvylet-media-state", session }).catch(() => {});
  }

  chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
    if (message?.type !== "auvylet-media-command" || message.frameURL !== location.href) return;
    const item = media();
    if (!item) return;
    (async () => {
      switch (message.action) {
        case "playpause":
          if (item.paused) await item.play();
          else item.pause();
          break;
        case "next":
          clickControl([".ytp-next-button", "ytmusic-player-bar .next-button", "[data-testid='control-button-skip-forward']", ".skipControl__next"]);
          break;
        case "previous":
          clickControl([".ytp-prev-button", "ytmusic-player-bar .previous-button", "[data-testid='control-button-skip-back']", ".skipControl__previous"]);
          break;
        case "seek":
          if (Number.isFinite(message.position) && Number.isFinite(item.duration) && item.duration > 0) {
            item.currentTime = Math.max(0, Math.min(item.duration, message.position));
          }
          break;
        default: return;
      }
      publish();
      sendResponse({ ok: true });
    })().catch(() => {});
    return true;
  });

  for (const event of ["play", "pause", "ended", "loadedmetadata", "seeked"]) {
    document.addEventListener(event, publish, true);
  }
  setInterval(publish, 1500);
  publish();
})();
