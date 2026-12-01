'use strict';

/*
 * End-to-end agent test on a throwaway port and Desktop folder. It covers the
 * authenticated desktop inventory, icon bytes, launch-by-id, window actions and
 * rejection of an unknown shortcut id.
 */

const assert = require('node:assert/strict');
const fs = require('node:fs');
const net = require('node:net');
const os = require('node:os');
const path = require('node:path');
const { execFileSync, spawn } = require('node:child_process');

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'cc-agent-test-'));
const desktopDir = path.join(root, 'Desktop');
const filesDir = path.join(root, 'Files');
const configPath = path.join(__dirname, 'agent.config.json');
const token = 'test-' + Date.now().toString(16);

function quote(value) {
  return "'" + String(value).replace(/'/g, "''") + "'";
}

function createShortcuts() {
  fs.mkdirSync(desktopDir, { recursive: true });
  const lnk = path.join(desktopDir, 'Agent Test Window.lnk');
  const url = path.join(desktopDir, 'Agent Test Site.url');
  execFileSync('powershell.exe', [
    '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command',
    [
      '$w = New-Object -ComObject WScript.Shell;',
      `$s = $w.CreateShortcut(${quote(lnk)});`,
      '$s.TargetPath = Join-Path $env:WINDIR "System32\\WindowsPowerShell\\v1.0\\powershell.exe";',
      '$s.Arguments = \'-NoProfile -NoExit -Command ""$Host.UI.RawUI.WindowTitle = \'\'CC Agent Test Window\'\'; Start-Sleep -Seconds 300""\';',
      '$s.WindowStyle = 1;',
      '$s.Save();',
      `$u = $w.CreateShortcut(${quote(url)});`,
      '$u.TargetPath = "https://example.com";',
      '$u.Save();',
    ].join(' '),
  ], { windowsHide: true });
}

function freePort() {
  return new Promise((resolve, reject) => {
    const server = net.createServer();
    server.on('error', reject);
    server.listen(0, '127.0.0.1', () => {
      const port = server.address().port;
      server.close(() => resolve(port));
    });
  });
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function main() {
  if (process.platform !== 'win32') {
    console.log('SKIP: the agent test is Windows-only');
    return;
  }

  createShortcuts();
  fs.mkdirSync(filesDir, { recursive: true });
  const hadConfig = fs.existsSync(configPath);
  const port = await freePort();
  const child = spawn(process.execPath, ['server.js'], {
    cwd: __dirname,
    env: {
      ...process.env,
      AGENT_PORT: String(port),
      AGENT_TOKEN: token,
      AGENT_DESKTOP_DIRS: desktopDir,
      AGENT_FILE_ROOTS: 'share=' + filesDir,
    },
    windowsHide: true,
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let output = '';
  child.stdout.on('data', (data) => { output += data.toString(); });
  child.stderr.on('data', (data) => { output += data.toString(); });

  const base = `http://127.0.0.1:${port}`;
  const headers = { 'X-Agent-Token': token, 'Content-Type': 'application/json' };
  const api = async (pathname, options = {}) => {
    const response = await fetch(base + pathname, { ...options, headers: { ...headers, ...(options.headers || {}) } });
    const type = response.headers.get('content-type') || '';
    const body = type.includes('application/json') ? await response.json() : Buffer.from(await response.arrayBuffer());
    return { status: response.status, headers: response.headers, body };
  };

  let launchedWindow = null;
  try {
    let status;
    for (let attempt = 0; attempt < 60; attempt += 1) {
      if (child.exitCode !== null) throw new Error('agent exited:\n' + output);
      try {
        const response = await api('/status');
        if (response.status === 200) { status = response.body; break; }
      } catch {}
      await sleep(250);
    }
    assert.ok(status, 'agent did not become ready:\n' + output);
    assert.equal(status.ok, true);
    assert.equal(status.desktop, true);
    assert.ok(status.windowActions.includes('minimize'));
    assert.ok(status.windowActions.includes('close'));

    const unauthorized = await fetch(base + '/desktop/apps');
    assert.equal(unauthorized.status, 401);

    const inventory = await api('/desktop/apps');
    assert.equal(inventory.status, 200);
    assert.equal(inventory.body.ok, true);
    assert.equal(inventory.body.apps.length, 2);
    assert.deepEqual(inventory.body.apps.map((app) => app.title), ['Agent Test Site', 'Agent Test Window']);
    const app = inventory.body.apps.find((item) => item.title === 'Agent Test Window');
    assert.ok(app, 'the launchable test shortcut is missing');

    const icon = await api(`/desktop/apps/${app.id}/icon`);
    assert.equal(icon.status, 200);
    assert.equal(icon.headers.get('content-type'), 'image/png');
    assert.equal(icon.body.subarray(0, 8).toString('hex'), '89504e470d0a1a0a');

    const beforeWindows = await api('/windows');
    const beforeHwnds = new Set(beforeWindows.body.windows.map((window) => window.hwnd));

    const launch = await api('/desktop/apps/launch', {
      method: 'POST',
      body: JSON.stringify({ id: app.id }),
    });
    assert.equal(launch.status, 200);
    assert.equal(launch.body.ok, true);

    for (let attempt = 0; attempt < 30; attempt += 1) {
      await sleep(300);
      const windows = await api('/windows');
      launchedWindow = windows.body.windows.find((window) =>
        window.title.includes('CC Agent Test Window') && !beforeHwnds.has(window.hwnd)
      ) || null;
      if (launchedWindow && launchedWindow.state === 'normal') break;
    }
    assert.ok(launchedWindow, 'the shortcut did not open a test window');

    const minimize = await api('/windows/action', {
      method: 'POST',
      body: JSON.stringify({ hwnd: launchedWindow.hwnd, action: 'minimize' }),
    });
    assert.equal(minimize.status, 200);
    assert.equal(minimize.body.ok, true);

    const restore = await api('/windows/action', {
      method: 'POST',
      body: JSON.stringify({ hwnd: launchedWindow.hwnd, action: 'restore' }),
    });
    assert.equal(restore.status, 200);
    assert.equal(restore.body.ok, true);

    const stale = await api('/desktop/apps/launch', {
      method: 'POST',
      body: JSON.stringify({ id: '0'.repeat(64) }),
    });
    assert.equal(stale.status, 409);

    const close = await api('/windows/action', {
      method: 'POST',
      body: JSON.stringify({ hwnd: launchedWindow.hwnd, action: 'close' }),
    });
    assert.equal(close.status, 200);
    assert.equal(close.body.ok, true);

    let stillThere = null;
    for (let attempt = 0; attempt < 30; attempt += 1) {
      await sleep(300);
      const windows = await api('/windows');
      stillThere = windows.body.windows.find((window) => window.hwnd === launchedWindow.hwnd) || null;
      if (!stillThere) break;
    }
    assert.equal(stillThere, null, 'the launched window did not close');

    console.log('PASS authenticated desktop inventory, icon, launch, window actions, stale-id refusal');
  } finally {
    // If an assertion failed after the launch, close only the window this test
    // created; never touch another PowerShell console or the owner's browser.
    if (launchedWindow) {
      try {
        execFileSync('powershell.exe', [
          '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File',
          path.join(__dirname, 'windows.ps1'), '-Hwnd', String(launchedWindow.hwnd), '-Action', 'close',
        ], { windowsHide: true, timeout: 5000 });
      } catch {}
    }
    child.kill();
    await sleep(300);
    if (!hadConfig) {
      try { fs.rmSync(configPath, { force: true }); } catch {}
    }
    try { fs.rmSync(root, { recursive: true, force: true }); } catch {}
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
