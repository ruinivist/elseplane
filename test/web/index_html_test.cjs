const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

// Runs the inline scripts as the browser would, up to where Flutter loads.
function loadPage({ navigator = { platform: 'Linux' }, storage = () => null } = {}) {
  const html = fs.readFileSync(path.join(__dirname, '../../web/index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script>/gi)]
    .filter(([, attributes]) => !/\bsrc\s*=/i.test(attributes))
    .map(([, , source]) => source);
  const listeners = new Map();
  const window = {
    addEventListener(type, listener, options) {
      const registered = listeners.get(type) ?? [];
      registered.push({ listener, options });
      listeners.set(type, registered);
    },
  };
  const root = { dataset: {} };
  const themeColor = {};

  // Resolves a :root property the way the page does: the rule for the chosen theme, or else the default one.
  function rootStyle(property) {
    const value = (selector) => {
      const start = html.indexOf(`${selector} {`);
      return start < 0 ? undefined : html.slice(start, html.indexOf('}', start)).match(`${property}: ([^;]+);`)?.[1];
    };
    return value(`:root[data-theme="${root.dataset.theme}"]`) ?? value(':root');
  }

  for (const [index, source] of scripts.entries()) {
    vm.runInNewContext(source, {
      window,
      navigator,
      localStorage: { getItem: (key) => storage(key) },
      document: {
        documentElement: root,
        getElementById: (id) => (id === 'flutterweb-theme' ? themeColor : { remove() {} }),
      },
      getComputedStyle: () => ({ getPropertyValue: rootStyle }),
    }, { filename: `web/index.html inline script ${index + 1}` });
  }

  return { listeners, colorScheme: rootStyle('color-scheme'), canvas: rootStyle('--canvas'), themeColor };
}

test('the saved theme colors the loader and the browser bar', () => {
  const light = loadPage({ storage: (key) => (key === 'elseplane.theme' ? '"starless-light"' : null) });
  assert.equal(light.colorScheme, 'light');
  assert.equal(light.themeColor.content, light.canvas);
  assert.notEqual(light.canvas, loadPage().canvas);
});

test('the loader uses the default theme when no known one can be read', () => {
  const defaults = loadPage();
  assert.equal(defaults.colorScheme, 'dark');
  assert.equal(defaults.themeColor.content, defaults.canvas);
  for (const [problem, storage] of Object.entries({
    blocked: () => { throw new Error('SecurityError'); },
    unknown: () => '"no-such-theme"',
    broken: () => 'starless-light',
    'not text': () => '["starless-light"]',
  })) {
    const page = loadPage({ storage });
    assert.equal(page.colorScheme, 'dark', problem);
    assert.equal(page.themeColor.content, defaults.canvas, problem);
  }
});

test('middle mouse defaults are prevented without stopping propagation', () => {
  const { listeners } = loadPage();
  assert.deepEqual([...listeners.keys()].sort(), ['auxclick', 'flutter-first-frame', 'keydown', 'mousedown']);
  for (const type of ['mousedown', 'auxclick']) {
    const [registration] = listeners.get(type);
    assert.equal(registration.options, true, `${type} listener uses capture phase`);

    for (const button of [0, 1, 2]) {
      let defaultPrevented = false;
      registration.listener({
        button,
        preventDefault() { defaultPrevented = true; },
        stopPropagation() { assert.fail(`${type} stopped propagation`); },
      });
      assert.equal(defaultPrevented, button === 1, `${type} button ${button}`);
    }
  }
});

test('only the platform bookmark shortcut is suppressed and still reaches Flutter', () => {
  for (const [navigator, command, opposite] of [
    [{ platform: 'Linux x86_64' }, 'ctrlKey', 'metaKey'],
    [{ platform: 'MacIntel' }, 'metaKey', 'ctrlKey'],
    [{ userAgentData: { platform: 'macOS' } }, 'metaKey', 'ctrlKey'],
  ]) {
    const [registration] = loadPage({ navigator }).listeners.get('keydown');
    assert.equal(registration.options, true);
    function prevented(keys) {
      let blocked = false;
      registration.listener({ key: 'd', ...keys, preventDefault() { blocked = true; } });
      return blocked;
    }
    assert.equal(prevented({ [command]: true }), true);
    assert.equal(prevented({ [opposite]: true }), false);
    assert.equal(prevented({ [command]: true, key: 'f' }), false);
    for (const extra of ['altKey', 'shiftKey', opposite]) {
      assert.equal(prevented({ [command]: true, [extra]: true }), false);
    }
  }
});
