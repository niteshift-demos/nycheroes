import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

const shell = readFileSync(new URL('./game.html', import.meta.url), 'utf8');
const bootScript = shell.split('<script>').at(-1).split('</script>')[0];

function boot({ browserContext = null, rendererContext, error, pending, portrait = false } = {}) {
  const elements = new Map();
  const probes = [];
  const starts = [];
  let focused;
  let onOrientationChange;
  const orientation = {
    matches: portrait,
    addEventListener(_type, listener) { onOrientationChange = listener; },
  };
  const element = id => {
    if (!elements.has(id)) elements.set(id, {
      hidden: true, textContent: '', addEventListener() {}, setAttribute() {}, removeAttribute() {},
      toggleAttribute(name, on) { this[name] = on; },
      focus() { focused = id; },
    });
    return elements.get(id);
  };
  const canvas = element('canvas');
  canvas.getContext = () => rendererContext;
  const document = {
    documentElement: { requestFullscreen() {} },
    fullscreenEnabled: true,
    body: { classList: { toggle() {} } },
    getElementById: element,
    createElement: () => ({ getContext: (...args) => { probes.push(args); return browserContext; } }),
  };
  class Engine {
    startGame({ onProgress }) {
      starts.push(true);
      onProgress(5, 10);
      if (error) return Promise.reject(error);
      return Promise.resolve(pending).then(() => {
        canvas.getContext('webgl2', { alpha: false });
      });
    }
  }
  const finished = runInNewContext(bootScript.replace('$GODOT_CONFIG', '{}'), {
    document, Engine, URLSearchParams, window: {}, screen: {}, location: { search: '' },
    navigator: { userAgent: '', platform: '' },
    matchMedia: query => query === '(orientation: portrait)' ? orientation : { matches: portrait },
    console: { error() {} },
  });
  return {
    element, canvas, probes, starts, finished, focused: () => focused,
    setPortrait(on) { orientation.matches = on; onOrientationChange(); },
  };
}

test('starts Godot before diagnosing WebGL, even while loading is pending', async () => {
  const pending = Promise.withResolvers();
  const { element, canvas, probes, starts, finished } = boot({ rendererContext: {}, pending: pending.promise });
  assert.equal(starts.length, 1);
  assert.equal(element('progress-percent').textContent, '50%');
  assert.equal(element('failure').hidden, true);
  assert.equal(probes.length, 0);
  pending.resolve();
  await finished;
  assert.equal(canvas.hidden, false);
  assert.equal(probes.length, 0);
});

test('a dummy renderer only gets a WebGL message if a plain context request returns null', async () => {
  for (const browserContext of [null, {}]) {
    const { element, canvas, probes, finished } = boot({ browserContext });
    await finished;
    assert.deepEqual(probes, [['webgl2']]);
    assert.match(element('failure-message').textContent,
      browserContext === null ? /needs WebGL 2/ : /engine couldn’t start/);
    assert.equal(element('retry').hidden, false);
    assert.equal(canvas.hidden, true);
  }
});

test('download and engine rejections offer retry without probing WebGL', async () => {
  for (const name of ['GameDownloadError', 'CompileError']) {
    const { element, probes, finished } = boot({ error: Object.assign(new Error(), { name }) });
    await finished;
    assert.match(element('failure-message').textContent,
      name === 'GameDownloadError' ? /couldn’t download/ : /engine couldn’t start/);
    assert.equal(element('retry').hidden, false);
    assert.equal(probes.length, 0);
  }
});

test('portrait focus stays on the rotate overlay and returns to the canvas in landscape', async () => {
  const { canvas, element, focused, finished, setPortrait } = boot({ rendererContext: {}, portrait: true });
  await finished;
  assert.equal(canvas.inert, true);
  assert.equal(element('nyc-rotate').hidden, false);
  assert.equal(focused(), 'rotate-fullscreen');
  setPortrait(false);
  assert.equal(canvas.inert, false);
  assert.equal(element('nyc-rotate').hidden, true);
  assert.equal(focused(), 'canvas');
});
