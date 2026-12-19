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

  function publish() {
    const item = media();
    const metadata = navigator.mediaSession?.metadata;
    const session = item ? {
      title: String(metadata?.title || document.title || "Browser media").slice(0, 1024),
      artist: String(metadata?.artist || location.hostname).slice(0, 512),
      art: String(metadata?.artwork?.find(art => /^https:\/\//.test(art.src))?.src || "").slice(0, 8192),
      frameURL: location.href,
      duration: Number.isFinite(item.duration) ? Math.max(0, item.duration) : 0,
      position: Number.isFinite(item.currentTime) ? Math.max(0, item.currentTime) : 0,
      playing: !item.paused && !item.ended
    } : null;
    browser.runtime.sendMessage({ type: "auvylet-media-state", session }).catch(() => {});
  }

  browser.runtime.onMessage.addListener(async message => {
    if (message?.type !== "auvylet-media-command" || message.frameURL !== location.href) return;
    const item = media();
    if (!item) return;
    switch (message.action) {
      case "playpause": if (item.paused) await item.play(); else item.pause(); break;
      case "next": document.querySelector(".ytp-next-button")?.click(); break;
      case "previous": document.querySelector(".ytp-prev-button")?.click(); break;
      case "seek":
        if (Number.isFinite(message.position) && Number.isFinite(item.duration) && item.duration > 0) {
          item.currentTime = Math.max(0, Math.min(item.duration, message.position));
        }
        break;
      default: return;
    }
    publish();
  });

  for (const event of ["play", "pause", "ended", "loadedmetadata", "seeked"]) document.addEventListener(event, publish, true);
  setInterval(publish, 2000);
  publish();
})();
