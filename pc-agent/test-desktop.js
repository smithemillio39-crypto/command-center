'use strict';

/*
 * Re-runnable desktop-shortcut test. It uses a throwaway folder, creates real
 * .lnk/.url files there, and never touches the owner's Desktop.
 */

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { createDesktopService } = require('./desktop');

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'cc-desktop-test-'));
const otherDir = path.join(root, 'OtherDesktop');
const icons = path.join(root, 'icons');
const lnk = path.join(root, 'Test Notepad.lnk');
const url = path.join(root, 'Example.url');
const otherUrl = path.join(otherDir, 'Other Example.url');

function quote(value) {
  return "'" + String(value).replace(/'/g, "''") + "'";
}

function createFixtures() {
  fs.mkdirSync(otherDir, { recursive: true });
  const script = [
    '$w = New-Object -ComObject WScript.Shell;',
    `$s = $w.CreateShortcut(${quote(lnk)});`,
    '$s.TargetPath = Join-Path $env:WINDIR "System32\\notepad.exe";',
    '$s.Description = "Command Center test shortcut";',
    '$s.Save();',
    `$u = $w.CreateShortcut(${quote(url)});`,
    '$u.TargetPath = "https://example.com";',
    '$u.Save();',
    `$o = $w.CreateShortcut(${quote(otherUrl)});`,
    '$o.TargetPath = "https://example.org";',
    '$o.Save();',
  ].join(' ');
  execFileSync('powershell.exe', [
    '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', script,
  ], { windowsHide: true });
}

function pngSize(file) {
  const bytes = fs.readFileSync(file);
  assert.equal(bytes.subarray(0, 8).toString('hex'), '89504e470d0a1a0a', 'not a PNG');
  return { width: bytes.readUInt32BE(16), height: bytes.readUInt32BE(20) };
}

function notepadIds() {
  try {
    const output = execFileSync('powershell.exe', [
      '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command',
      '(Get-Process -Name notepad -ErrorAction SilentlyContinue).Id',
    ], { windowsHide: true }).toString().trim();
    return new Set(output.split(/\s+/).filter(Boolean).map(Number));
  } catch {
    return new Set();
  }
}

function closeNewNotepads(before) {
  const added = [...notepadIds()].filter((id) => !before.has(id));
  if (added.length === 0) return;
  execFileSync('powershell.exe', [
    '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command',
    `Stop-Process -Id ${added.join(',')} -Force -ErrorAction SilentlyContinue`,
  ], { windowsHide: true });
}

async function main() {
  if (process.platform !== 'win32') {
    console.log('SKIP: the desktop helper is Windows-only');
    return;
  }

  createFixtures();
  const initialNotepads = notepadIds();
  const desktop = createDesktopService({ dirs: [root], iconDir: icons });
  try {
    const first = await desktop.refresh();
    assert.equal(first.apps.length, 2, 'expected two shortcuts');
    assert.deepEqual(first.apps.map((app) => app.title), ['Example', 'Test Notepad']);
    assert.equal(new Set(first.apps.map((app) => app.id)).size, 2, 'ids are not unique');
    assert.ok(first.revision);

    const iconWidths = new Map();
    for (const app of first.apps) {
      const icon = desktop.icon(app.id);
      assert.ok(fs.existsSync(icon.path), `missing icon for ${app.title}`);
      const size = pngSize(icon.path);
      assert.ok(size.width >= 32 && size.height >= 32, `icon too small: ${size.width}x${size.height}`);
      iconWidths.set(app.title, size.width);
    }

    const renamed = path.join(root, 'Renamed Notepad.lnk');
    fs.renameSync(lnk, renamed);
    const afterRename = await desktop.refresh();
    assert.equal(afterRename.apps.length, 2);
    assert.ok(afterRename.apps.some((app) => app.title === 'Renamed Notepad'));
    assert.ok(!afterRename.apps.some((app) => app.title === 'Test Notepad'));

    fs.rmSync(url);
    const afterDelete = await desktop.refresh();
    assert.equal(afterDelete.apps.length, 1);
    assert.equal(afterDelete.apps[0].title, 'Renamed Notepad');

    await assert.rejects(
      () => desktop.launch('not-a-real-shortcut'),
      (error) => error.status === 409
    );

    const beforeLaunch = notepadIds();
    const launched = await desktop.launch(afterDelete.apps[0].id);
    assert.equal(launched, 'Renamed Notepad');
    await new Promise((resolve) => setTimeout(resolve, 1500));
    closeNewNotepads(beforeLaunch);

    const multi = createDesktopService({
      dirs: [root, otherDir],
      iconDir: path.join(root, 'icons-multi'),
    });
    try {
      const combined = await multi.refresh();
      assert.equal(combined.apps.length, 2, 'two Desktop folders were not combined');
      assert.equal(multi.dirs().length, 2, 'the helper collapsed the Desktop folders');
      assert.ok(combined.apps.some((app) => app.title === 'Renamed Notepad'));
      assert.ok(combined.apps.some((app) => app.title === 'Other Example'));
    } finally {
      multi.stop();
    }

    console.log('PASS desktop inventory, icon, rename, removal, two-folder sync, stale launch refusal');
    console.log('icons:', first.apps.map((app) => `${app.title}=${iconWidths.get(app.title)}px`).join(', '));
    console.log('launched:', launched);
  } finally {
    closeNewNotepads(initialNotepads);
    desktop.stop();
    fs.rmSync(root, { recursive: true, force: true });
  }
}

main().catch((error) => {
  console.error(error);
  try { fs.rmSync(root, { recursive: true, force: true }); } catch {}
  process.exitCode = 1;
});
