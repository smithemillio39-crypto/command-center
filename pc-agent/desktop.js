'use strict';

/*
 * Desktop shortcut service.
 *
 * The PowerShell helper reads the real Desktop folders, extracts the shell
 * icon, and returns paths to Node. Node never sends those paths to the phone:
 * the public inventory exposes only an opaque id, title and icon version.
 *
 * The cache is event-driven. FileSystemWatcher is not used here because Node's
 * fs.watch is enough for the two small folders and has no extra dependency; a
 * 30-second reconciliation covers missed events and a redirected Desktop.
 */

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const { execFile } = require('node:child_process');

const SCRIPT = path.join(__dirname, 'desktop.ps1');
const DEFAULT_ICON_DIR = path.join(os.tmpdir(), 'command-center-icons');
const REFRESH_DEBOUNCE_MS = 500;
const RECONCILE_MS = 30_000;

function run(exe, args, timeout = 30_000) {
  return new Promise((resolve, reject) => {
    execFile(exe, args, { timeout, windowsHide: true }, (error, stdout, stderr) => {
      if (error) {
        reject(new Error((stderr || error.message || '').toString().trim()));
        return;
      }
      resolve((stdout || '').toString().trim());
    });
  });
}

function quotePowerShell(value) {
  return "'" + String(value).replace(/'/g, "''") + "'";
}

function normalizeApps(raw) {
  const list = Array.isArray(raw) ? raw : raw ? [raw] : [];
  return list
    .map((item) => ({
      id: String(item && item.id ? item.id : ''),
      title: String(item && item.title ? item.title : ''),
      iconVersion: String(item && item.iconVersion ? item.iconVersion : ''),
      iconPath: item && item.iconPath ? path.resolve(String(item.iconPath)) : '',
      source: item && item.source ? path.resolve(String(item.source)) : '',
    }))
    .filter((item) => item.id && item.title && item.source)
    .sort((a, b) => a.title.localeCompare(b.title, undefined, { sensitivity: 'base' }));
}

function revisionOf(apps) {
  const material = apps.map((app) => [app.id, app.title, app.iconVersion]);
  return crypto.createHash('sha256').update(JSON.stringify(material)).digest('hex');
}

class DesktopError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

function createDesktopService(options = {}) {
  const iconDir = path.resolve(options.iconDir || DEFAULT_ICON_DIR);
  const configuredDirs = options.dirs
    ? options.dirs
    : process.env.AGENT_DESKTOP_DIRS
      ? process.env.AGENT_DESKTOP_DIRS.split(';').filter(Boolean)
      : null;

  let apps = [];
  let revision = '';
  let dirs = [];
  let started = false;
  let refreshPromise = null;
  let debounceTimer = null;
  let reconcileTimer = null;
  let watchers = new Map();

  fs.mkdirSync(iconDir, { recursive: true });

  function publicList() {
    return {
      revision,
      apps: apps.map(({ id, title, iconVersion }) => ({ id, title, iconVersion })),
    };
  }

  function find(id) {
    const key = String(id || '');
    return apps.find((app) => app.id === key) || null;
  }

  function closeWatchers() {
    for (const watcher of watchers.values()) {
      try { watcher.close(); } catch {}
    }
    watchers.clear();
  }

  function scheduleRefresh() {
    if (debounceTimer) clearTimeout(debounceTimer);
    debounceTimer = setTimeout(() => {
      refresh().catch((error) => console.error('desktop refresh failed: ' + error.message));
    }, REFRESH_DEBOUNCE_MS);
  }

  function ensureWatchers() {
    if (!started) return;
    const wanted = new Set(dirs);
    for (const [dir, watcher] of watchers.entries()) {
      if (!wanted.has(dir)) {
        try { watcher.close(); } catch {}
        watchers.delete(dir);
      }
    }
    for (const dir of dirs) {
      if (watchers.has(dir) || !fs.existsSync(dir)) continue;
      try {
        const watcher = fs.watch(dir, { persistent: false }, () => scheduleRefresh());
        watcher.on('error', () => {
          try { watcher.close(); } catch {}
          watchers.delete(dir);
        });
        watchers.set(dir, watcher);
      } catch {
        // A missing/locked Desktop is retried on the next reconciliation.
      }
    }
  }

  async function refresh() {
    if (refreshPromise) return refreshPromise;

    refreshPromise = (async () => {
      const args = [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        SCRIPT,
        '-List',
        '-IconDir',
        iconDir,
      ];
      if (configuredDirs && configuredDirs.length > 0) {
        args.push('-Dirs', configuredDirs.join(';'));
      }

      const output = await run('powershell.exe', args);
      const text = output.replace(/^\uFEFF/, '').trim() || '{}';
      let payload;
      try {
        payload = JSON.parse(text);
      } catch {
        throw new Error('desktop helper returned invalid JSON');
      }
      if (!payload || payload.ok !== true) {
        throw new Error(payload && payload.error ? payload.error : 'desktop helper failed');
      }

      apps = normalizeApps(payload.apps);
      revision = revisionOf(apps);
      dirs = Array.isArray(payload.dirs)
        ? payload.dirs.map((dir) => path.resolve(String(dir))).filter(Boolean)
        : [];
      ensureWatchers();
      return publicList();
    })().finally(() => {
      refreshPromise = null;
    });

    return refreshPromise;
  }

  function start() {
    if (started) return;
    started = true;
    ensureWatchers();
    refresh().catch((error) => console.error('desktop initial refresh failed: ' + error.message));
    reconcileTimer = setInterval(() => {
      refresh().catch((error) => console.error('desktop reconciliation failed: ' + error.message));
    }, RECONCILE_MS);
    reconcileTimer.unref();
  }

  function stop() {
    started = false;
    if (debounceTimer) clearTimeout(debounceTimer);
    if (reconcileTimer) clearInterval(reconcileTimer);
    debounceTimer = null;
    reconcileTimer = null;
    closeWatchers();
  }

  async function launch(id) {
    const app = find(id);
    if (!app) throw new DesktopError(409, 'that shortcut is no longer on the PC');
    if (!/\.(lnk|url)$/i.test(app.source)) {
      throw new DesktopError(400, 'that item is not a launchable shortcut');
    }
    if (!fs.existsSync(app.source)) {
      throw new DesktopError(409, 'that shortcut file has been removed');
    }

    await run('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'Bypass',
      '-Command',
      `Start-Process -FilePath ${quotePowerShell(app.source)}`,
    ], 15_000);
    return app.title;
  }

  function icon(id) {
    const app = find(id);
    if (!app) throw new DesktopError(404, 'shortcut not found');
    if (!app.iconPath || !fs.existsSync(app.iconPath)) {
      throw new DesktopError(404, 'shortcut icon not available');
    }
    return {
      path: app.iconPath,
      version: app.iconVersion,
    };
  }

  return {
    start,
    stop,
    refresh,
    list: publicList,
    launch,
    icon,
    find,
    dirs: () => [...dirs],
    iconDir,
  };
}

module.exports = { createDesktopService, DesktopError, normalizeApps, revisionOf };
