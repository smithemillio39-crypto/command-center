'use strict';

/*
 * Drives a disposable Notepad window through every window action. It never
 * targets a window that existed before the test and closes only the window it
 * created.
 */

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

const helper = path.join(__dirname, 'windows.ps1');
const file = path.join(os.tmpdir(), `cc-window-test-${process.pid}-${Date.now()}.txt`);

function powershell(args) {
  return execFileSync('powershell.exe', [
    '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', helper, ...args,
  ], { windowsHide: true }).toString().replace(/^\uFEFF/, '').trim();
}

function listWindows() {
  const text = powershell(['-List']);
  const parsed = JSON.parse(text || '[]');
  return Array.isArray(parsed) ? parsed : [parsed];
}

function act(hwnd, action) {
  const text = powershell(['-Hwnd', String(hwnd), '-Action', action]);
  const parsed = JSON.parse(text || '{}');
  assert.equal(parsed.ok, true, `${action} was rejected`);
  assert.equal(parsed.action, action);
}

function waitFor(predicate, timeoutMs = 10_000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    const value = predicate();
    if (value) return value;
    execFileSync('powershell.exe', ['-NoProfile', '-Command', 'Start-Sleep -Milliseconds 250'], { windowsHide: true });
  }
  return null;
}

function findNotepad() {
  return listWindows().find((window) => window.title.includes(path.basename(file))) || null;
}

async function main() {
  if (process.platform !== 'win32') {
    console.log('SKIP: window actions are Windows-only');
    return;
  }

  fs.writeFileSync(file, 'Command Center window action test.\r\n');
  let launchedPid = 0;
  try {
    const output = execFileSync('powershell.exe', [
      '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command',
      `$p = Start-Process -FilePath notepad.exe -ArgumentList ${JSON.stringify(file)} -PassThru; $p.Id`,
    ], { windowsHide: true }).toString().trim();
    launchedPid = Number(output) || 0;

    const first = waitFor(findNotepad);
    assert.ok(first, 'Notepad window did not appear');
    assert.ok(['normal', 'maximized'].includes(first.state), `unexpected initial state ${first.state}`);

    act(first.hwnd, 'minimize');
    const minimized = waitFor(() => {
      const window = findNotepad();
      return window && window.state === 'minimized' ? window : null;
    });
    assert.ok(minimized, 'window did not minimize');

    act(first.hwnd, 'restore');
    const restored = waitFor(() => {
      const window = findNotepad();
      return window && window.state === 'normal' ? window : null;
    });
    assert.ok(restored, 'window did not restore');

    act(first.hwnd, 'maximize');
    const maximized = waitFor(() => {
      const window = findNotepad();
      return window && window.state === 'maximized' ? window : null;
    });
    assert.ok(maximized, 'window did not maximize');

    act(first.hwnd, 'restore');
    const restoredAgain = waitFor(() => {
      const window = findNotepad();
      return window && window.state === 'normal' ? window : null;
    });
    assert.ok(restoredAgain, 'window did not restore from maximized');

    act(first.hwnd, 'close');
    const closed = waitFor(() => !findNotepad(), 10_000);
    assert.ok(closed, 'window did not close after WM_CLOSE');

    console.log('PASS window state, minimize, restore, maximize, graceful close');
  } finally {
    try { fs.rmSync(file, { force: true }); } catch {}
    if (launchedPid > 0) {
      try {
        execFileSync('powershell.exe', [
          '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command',
          `Get-Process -Id ${launchedPid} -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue`,
        ], { windowsHide: true });
      } catch {}
    }
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
