const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const root = path.resolve(__dirname, '../../Resources/BrowserMedia/firefox');
const source = name => fs.readFileSync(path.join(root, name), 'utf8');
const flush = () => new Promise(resolve => setImmediate(resolve));

function content() {
  const messages = [], commands = [];
  const pausedAd = { currentSrc: 'ad', readyState: 4, paused: true, ended: false, duration: 600, currentTime: 0 };
  const playing = { currentSrc: 'song', readyState: 4, paused: false, ended: false, duration: 180, currentTime: 42,
    pause() { this.paused = true; }, async play() { this.paused = false; } };
  const context = {
    browser: { runtime: { sendMessage: async message => messages.push(message), onMessage: { addListener: listener => commands.push(listener) } } },
    document: { title: 'Tab title', querySelectorAll: () => [pausedAd, playing], addEventListener() {}, querySelector: () => null },
    navigator: { mediaSession: { metadata: { title: 'Actual song', artist: 'Artist', artwork: [{ src: 'https://example.test/art.jpg' }] } } },
    location: { href: 'https://example.test/player', hostname: 'example.test' }, setInterval() {}
  };
  vm.runInNewContext(source('content.js'), context);
  return { messages, commands, playing };
}

test('content reports the playing track rather than an earlier paused ad', () => {
  const { messages } = content();
  assert.equal(messages[0].session.title, 'Actual song');
  assert.equal(messages[0].session.position, 42);
  assert.equal(messages[0].session.playing, true);
});

test('controls reject a navigated frame and clamp seeks to real media duration', async () => {
  const { commands, playing, messages } = content();
  await commands[0]({ type: 'auvylet-media-command', action: 'playpause', frameURL: 'https://different.test/' });
  assert.equal(playing.paused, false);
  await commands[0]({ type: 'auvylet-media-command', action: 'seek', position: 900, frameURL: 'https://example.test/player' });
  assert.equal(playing.currentTime, 180);
  await commands[0]({ type: 'auvylet-media-command', action: 'playpause', frameURL: 'https://example.test/player' });
  assert.equal(playing.paused, true);
  assert.equal(messages.at(-1).session.duration, 180);
  assert.equal(messages.at(-1).session.position, 180);
});

async function background() {
  const sent = [], controls = [];
  let onMessage, onUpdated, tick, reply = {};
  const tab = { id: 5, windowId: 2, url: 'https://example.test/player', title: 'Player' };
  const context = {
    browser: {
      runtime: { id: 'auvylet-media@auvylet.local', onMessage: { addListener: fn => onMessage = fn },
        sendNativeMessage: async (host, state) => { sent.push({ host, state }); return reply; } },
      tabs: { query: async () => [tab], get: async () => tab, sendMessage: async (...args) => controls.push(args),
        onRemoved: { addListener() {} }, onUpdated: { addListener: fn => onUpdated = fn } },
      storage: { local: { get: async () => ({}), set: async () => {} } },
      browserAction: { setBadgeText: async () => {}, setTitle: async () => {}, onClicked: { addListener() {} } }
    }, setInterval: fn => tick = fn
  };
  vm.runInNewContext(source('background.js'), context);
  await flush();
  return { sent, controls, tick, onUpdated, tab, setReply: value => reply = value,
    report: frame => onMessage({ type: 'auvylet-media-state', session: { title: 'Track', duration: 180, position: 42, playing: true, frameURL: 'https://frame.test/' } },
      { id: 'auvylet-media@auvylet.local', tab, frameId: frame }) };
}

test('native snapshots retain independent frame targets and only control the selected frame', async () => {
  const bridge = await background();
  bridge.report(0); bridge.report(3);
  bridge.setReply({ command: { id: 'one', window: 2, tab: 5, frame: 3, url: bridge.tab.url, action: 'playpause' } });
  await bridge.tick();
  const { state, host } = bridge.sent.at(-1);
  assert.equal(host, 'com.auvylet.media');
  assert.equal(state.sessions.length, 2);
  assert.equal(state.sessions[1].frame, 3);
  assert.equal(state.sessions[1].url, bridge.tab.url);
  assert.equal(bridge.controls.length, 1);
  assert.equal(bridge.controls[0][2].frameId, 3);
});

test('navigation discards cached playback and rejects commands for the old URL', async () => {
  const bridge = await background(); bridge.report(0);
  bridge.setReply({ command: { id: 'two', window: 2, tab: 5, frame: 0, url: 'https://old.test/', action: 'playpause' } });
  await bridge.tick();
  assert.equal(bridge.controls.length, 0);
  bridge.onUpdated(5, { status: 'loading' });
  await bridge.tick();
  assert.equal(bridge.sent.at(-1).state.sessions.length, 0);
});
