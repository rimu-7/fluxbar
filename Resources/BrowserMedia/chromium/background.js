"use strict";

const host = "com.auvylet.media";
const frames = new Map();
const handledCommands = new Set();
let sharing = true;
let refreshing = false;
let pollTimer = null;

function clearTab(tab) {
  for (const [key, value] of frames) if (value.tab === tab) frames.delete(key);
}

chrome.runtime.onMessage.addListener((message, sender) => {
  if (message?.type !== "auvylet-media-state" || !sender.tab || sender.id !== chrome.runtime.id) return;
  const tab = sender.tab.id;
  const frame = sender.frameId ?? 0;
  const key = `${tab}:${frame}`;
  if (!message.session) { frames.delete(key); return; }
  const state = message.session;
  if (typeof state.title !== "string" || !Number.isFinite(state.duration) || !Number.isFinite(state.position)) return;
  frames.set(key, { ...state, tab, frame, window: sender.tab.windowId, seenAt: Date.now() });
  schedulePoll();
});

chrome.tabs.onRemoved.addListener(clearTab);
chrome.tabs.onUpdated.addListener((tab, changed) => {
  if (changed.url || changed.status === "loading") clearTab(tab);
});

async function execute(command) {
  if (!sharing || !command || typeof command.id !== "string" || handledCommands.has(command.id)) return;
  if (!Number.isInteger(command.tab) || !Number.isInteger(command.window) || !Number.isInteger(command.frame)) return;
  if (!["playpause", "next", "previous", "seek"].includes(command.action)) return;
  handledCommands.add(command.id);
  if (handledCommands.size > 128) handledCommands.delete(handledCommands.values().next().value);
  const tab = await chrome.tabs.get(command.tab);
  if (tab.windowId !== command.window || tab.url !== command.url) return;
  const known = frames.get(`${command.tab}:${command.frame}`);
  if (!known || Date.now() - known.seenAt > 12000) return;
  await chrome.tabs.sendMessage(command.tab, {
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
    const tabs = new Map((await chrome.tabs.query({})).map(tab => [tab.id, tab]));
    const sessions = [];
    for (const [key, state] of frames) {
      const tab = tabs.get(state.tab);
      if (!tab || Date.now() - state.seenAt > 12000) { frames.delete(key); continue; }
      if (!sharing || !/^https?:\/\//.test(tab.url || "")) continue;
      sessions.push({
        window: tab.windowId, tab: state.tab, frame: state.frame, url: tab.url.slice(0, 4096),
        title: (state.title || tab.title || "Browser media").slice(0, 1024),
        artist: (state.artist || "Browser").slice(0, 512),
        art: (state.art || "").slice(0, 8192),
        duration: Math.max(0, state.duration), position: Math.max(0, state.position), playing: state.playing === true
      });
    }
    sessions.sort((a, b) => Number(b.playing) - Number(a.playing));
    const bounded = sessions.slice(0, 24);
    while (bounded.length && JSON.stringify(bounded).length > 60000) bounded.pop();
    const response = await chrome.runtime.sendNativeMessage(host, {
      type: "state",
      browser: "chromium",
      sessions: bounded,
      updatedAt: new Date().toISOString()
    });
    await chrome.action.setBadgeText({ text: sharing ? "" : "Off" });
    if (response?.command) await execute(response.command);
  } catch (error) {
    await chrome.action.setBadgeText({ text: "!" }).catch(() => {});
    await chrome.action.setTitle({ title: "Auvylet: open the Mac app to connect browser media" }).catch(() => {});
  } finally {
    refreshing = false;
    schedulePoll();
  }
}

function schedulePoll() {
  if (typeof setTimeout !== "function") return;
  if (pollTimer) clearTimeout(pollTimer);
  const delay = frames.size > 0 ? 800 : 2000;
  pollTimer = setTimeout(refresh, delay);
}

chrome.action.onClicked.addListener(async () => {
  sharing = !sharing;
  await chrome.storage.local.set({ sharing });
  await chrome.action.setTitle({ title: sharing ? "Pause Auvylet media sharing" : "Resume Auvylet media sharing" });
  await refresh();
});

chrome.alarms.create("auvylet-keepalive", { periodInMinutes: 0.5 });
chrome.alarms.onAlarm.addListener(alarm => {
  if (alarm.name === "auvylet-keepalive") refresh();
});

chrome.storage.local.get("sharing").then(saved => {
  sharing = saved.sharing !== false;
  refresh();
});
