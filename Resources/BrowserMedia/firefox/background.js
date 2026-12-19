"use strict";

const host = "com.auvylet.media";
const frames = new Map();
const handledCommands = new Set();
let sharing = true;
let refreshing = false;

function clearTab(tab) {
  for (const [key, value] of frames) if (value.tab === tab) frames.delete(key);
}

browser.runtime.onMessage.addListener((message, sender) => {
  if (message?.type !== "auvylet-media-state" || !sender.tab || sender.id !== browser.runtime.id) return;
  const tab = sender.tab.id;
  const frame = sender.frameId ?? 0;
  const key = `${tab}:${frame}`;
  if (!message.session) { frames.delete(key); return; }
  const state = message.session;
  if (typeof state.title !== "string" || !Number.isFinite(state.duration) || !Number.isFinite(state.position)) return;
  frames.set(key, { ...state, tab, frame, window: sender.tab.windowId, seenAt: Date.now() });
});

browser.tabs.onRemoved.addListener(clearTab);
browser.tabs.onUpdated.addListener((tab, changed) => {
  if (changed.url || changed.status === "loading") clearTab(tab);
});

async function execute(command) {
  if (!sharing || !command || typeof command.id !== "string" || handledCommands.has(command.id)) return;
  if (!Number.isInteger(command.tab) || !Number.isInteger(command.window) || !Number.isInteger(command.frame)) return;
  if (!["playpause", "next", "previous", "seek"].includes(command.action)) return;
  handledCommands.add(command.id);
  if (handledCommands.size > 128) handledCommands.delete(handledCommands.values().next().value);
  const tab = await browser.tabs.get(command.tab);
  if (tab.windowId !== command.window || tab.url !== command.url) return;
  const known = frames.get(`${command.tab}:${command.frame}`);
  if (!known || Date.now() - known.seenAt > 10000) return;
  await browser.tabs.sendMessage(command.tab, {
    type: "auvylet-media-command",
    action: command.action,
    position: command.position,
    frameURL: known.frameURL
  }, { frameId: command.frame });
}

async function refresh() {
  if (refreshing) return;
  refreshing = true;
  try {
    const tabs = new Map((await browser.tabs.query({})).map(tab => [tab.id, tab]));
    const sessions = [];
    for (const [key, state] of frames) {
      const tab = tabs.get(state.tab);
      if (!tab || Date.now() - state.seenAt > 10000) { frames.delete(key); continue; }
      if (!sharing || !/^https?:\/\//.test(tab.url || "")) continue;
      sessions.push({
        window: tab.windowId, tab: state.tab, frame: state.frame, url: tab.url.slice(0, 4096),
        title: (state.title || tab.title || "Browser media").slice(0, 1024),
        artist: (state.artist || "Firefox").slice(0, 512),
        art: (state.art || "").slice(0, 8192),
        duration: Math.max(0, state.duration), position: Math.max(0, state.position), playing: state.playing === true
      });
    }
    sessions.sort((a, b) => Number(b.playing) - Number(a.playing));
    const bounded = sessions.slice(0, 24);
    while (bounded.length && JSON.stringify(bounded).length > 60000) bounded.pop();
    const response = await browser.runtime.sendNativeMessage(host, {
      type: "state", sessions: bounded, updatedAt: new Date().toISOString()
    });
    await browser.browserAction.setBadgeText({ text: sharing ? "" : "Off" });
    if (response?.command) await execute(response.command);
  } catch (error) {
    // No network fallback: a missing native host stays a local setup error.
    await browser.browserAction.setBadgeText({ text: "!" }).catch(() => {});
    await browser.browserAction.setTitle({ title: "Auvylet: open Media → Set up Firefox in the Mac app" }).catch(() => {});
  } finally { refreshing = false; }
}

browser.browserAction.onClicked.addListener(async () => {
  sharing = !sharing;
  await browser.storage.local.set({ sharing });
  await browser.browserAction.setTitle({ title: sharing ? "Pause Auvylet media sharing" : "Resume Auvylet media sharing" });
  await refresh();
});

browser.storage.local.get("sharing").then(saved => {
  sharing = saved.sharing !== false;
  refresh();
});
setInterval(refresh, 2000);
