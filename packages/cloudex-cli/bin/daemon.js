#!/usr/bin/env node
'use strict';

const fs = require('fs');
const path = require('path');
const os = require('os');
const crypto = require('crypto');
const { execFileSync, spawn } = require('child_process');

const GATEWAY = 'https://cloudex.bytex.work';
const HF_BASE = 'https://huggingface.co';
const IS_WIN = process.platform === 'win32';
const BASE_DIR = IS_WIN
  ? path.join(process.env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local'), 'CloudeX')
  : path.join(os.homedir(), '.cloudex');
const HOME_CFG_DIR = path.join(os.homedir(), '.cloudex');
const SESSION_FILE = path.join(BASE_DIR, 'session.json');
const LEGACY_CFG_FILE = path.join(HOME_CFG_DIR, 'pc_config.json');
const PID_FILE = path.join(BASE_DIR, 'daemon.pid');
const SYNC_INDEX_FILE = path.join(BASE_DIR, 'sync_index.json');
const MOUNT_DIR = path.join(BASE_DIR, 'Mount');

function readJsonSafe(file) {
  try {
    if (!fs.existsSync(file)) return null;
    return JSON.parse(fs.readFileSync(file, 'utf8'));
  } catch {
    return null;
  }
}

function writeJsonSafe(file, obj) {
  try {
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, JSON.stringify(obj, null, 2), 'utf8');
  } catch {}
}

function ensureMounted(drive) {
  if (!IS_WIN) return;
  const letter = String(drive || 'X').replace(/[^A-Za-z]/g, '').toUpperCase() || 'X';
  try {
    fs.mkdirSync(MOUNT_DIR, { recursive: true });
    if (!fs.existsSync(`${letter}:\\`)) {
      execFileSync('subst.exe', [`${letter}:`, MOUNT_DIR], { windowsHide: true, stdio: 'ignore' });
    }
  } catch {}
}

function unmountDrive(drive) {
  if (!IS_WIN) return;
  const letter = String(drive || 'X').replace(/[^A-Za-z]/g, '').toUpperCase() || 'X';
  try {
    execFileSync('subst.exe', [`${letter}:`, '/D'], { windowsHide: true, stdio: 'ignore' });
  } catch {}
  try {
    execFileSync(
      'reg.exe',
      ['delete', `HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\MountPoints2\\##${letter}`, '/f'],
      { windowsHide: true, stdio: 'ignore' }
    );
  } catch {}
  try {
    execFileSync(
      'reg.exe',
      ['delete', 'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Run', '/v', 'CloudeXPC', '/f'],
      { windowsHide: true, stdio: 'ignore' }
    );
  } catch {}
}

async function hfReadText(repoId, token, relPath) {
  const encoded = relPath.split('/').map(encodeURIComponent).join('/');
  const res = await fetch(`${HF_BASE}/datasets/${repoId}/resolve/main/${encoded}`, {
    headers: {
      Authorization: `Bearer ${token}`,
      'Cache-Control': 'no-cache',
    },
  });
  if (!res.ok) return null;
  return res.text();
}

async function hfCommitOps(repoId, token, ops, summary) {
  const lines = [
    JSON.stringify({ key: 'header', value: { summary } }),
    ...ops.map((op) => JSON.stringify(op)),
  ];
  const res = await fetch(`${HF_BASE}/api/datasets/${repoId}/commit/main`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/x-ndjson',
    },
    body: `${lines.join('\n')}\n`,
  });
  return res.ok;
}

async function removeDeviceFromVault(sess) {
  if (!sess || !sess.vaultRepoId || !sess.token || !sess.deviceId) return;
  try {
    const raw = await hfReadText(sess.vaultRepoId, sess.token, '.pc_devices.json');
    if (!raw) return;
    const parsed = JSON.parse(raw);
    const list = Array.isArray(parsed.devices) ? parsed.devices : [];
    const filtered = list.filter((d) => d && d.deviceId !== sess.deviceId);
    const payload = JSON.stringify(
      {
        version: 1,
        updatedAt: new Date().toISOString(),
        devices: filtered,
      },
      null,
      2
    );
    await hfCommitOps(
      sess.vaultRepoId,
      sess.token,
      [
        {
          key: 'file',
          value: {
            path: '.pc_devices.json',
            encoding: 'base64',
            content: Buffer.from(payload, 'utf8').toString('base64'),
          },
        },
      ],
      `Unregister PC ${sess.deviceId}`
    );
  } catch {}
}

async function performSelfUninstall(sess) {
  unmountDrive(sess?.drive || 'X');
  await removeDeviceFromVault(sess);
  if (sess?.deviceId) {
    await fetch(`${GATEWAY}/pc/device/ack-uninstall`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ deviceId: sess.deviceId }),
    }).catch(() => {});
  }
  try { if (fs.existsSync(SESSION_FILE)) fs.unlinkSync(SESSION_FILE); } catch {}
  try { if (fs.existsSync(LEGACY_CFG_FILE)) fs.unlinkSync(LEGACY_CFG_FILE); } catch {}
  try { if (fs.existsSync(PID_FILE)) fs.unlinkSync(PID_FILE); } catch {}
  try { if (fs.existsSync(SYNC_INDEX_FILE)) fs.unlinkSync(SYNC_INDEX_FILE); } catch {}

  if (IS_WIN) {
    try {
      const child = spawn(
        'cmd.exe',
        ['/c', `ping 127.0.0.1 -n 3 >nul & rmdir /s /q "${BASE_DIR}" & rmdir /s /q "${HOME_CFG_DIR}"`],
        { detached: true, windowsHide: true, stdio: 'ignore' }
      );
      child.unref();
    } catch {}
  } else {
    try { fs.rmSync(BASE_DIR, { recursive: true, force: true }); } catch {}
  }
  process.exit(0);
}

function walkLocalFiles(dir, baseDir = dir, acc = {}) {
  if (!fs.existsSync(dir)) return acc;
  const entries = fs.readdirSync(dir, { withFileTypes: true });
  for (const ent of entries) {
    if (ent.name.startsWith('.')) continue;
    const full = path.join(dir, ent.name);
    const rel = path.relative(baseDir, full).split(path.sep).join('/');
    if (ent.isDirectory()) {
      walkLocalFiles(full, baseDir, acc);
    } else if (ent.isFile()) {
      try {
        const st = fs.statSync(full);
        acc[rel] = { size: st.size, mtimeMs: Math.floor(st.mtimeMs), full };
      } catch {}
    }
  }
  return acc;
}

async function uploadLfsIfNeeded(repoId, token, relPath, buf, summary) {
  if (buf.length <= 4 * 1024 * 1024) {
    return hfCommitOps(
      repoId,
      token,
      [
        {
          key: 'file',
          value: {
            path: relPath,
            encoding: 'base64',
            content: buf.toString('base64'),
          },
        },
      ],
      summary
    );
  }
  const oid = crypto.createHash('sha256').update(buf).digest('hex');
  const batchRes = await fetch(`${HF_BASE}/datasets/${repoId}.git/info/lfs/objects/batch`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/vnd.git-lfs+json',
      Accept: 'application/vnd.git-lfs+json',
    },
    body: JSON.stringify({
      operation: 'upload',
      transfers: ['basic'],
      objects: [{ oid, size: buf.length }],
      hash_algo: 'sha256',
    }),
  });
  if (!batchRes.ok) return false;
  const batchJson = await batchRes.json();
  const obj = Array.isArray(batchJson?.objects) ? batchJson.objects[0] : null;
  const up = obj?.actions?.upload;
  if (up?.href) {
    const putRes = await fetch(up.href, {
      method: 'PUT',
      headers: up.header || {},
      body: buf,
    });
    if (!putRes.ok) return false;
  }
  return hfCommitOps(
    repoId,
    token,
    [
      {
        key: 'lfsFile',
        value: { path: relPath, algo: 'sha256', oid, size: buf.length },
      },
    ],
    summary
  );
}

let syncing = false;
async function runSyncPass(sess) {
  if (syncing || !sess?.pcRepoId || !sess?.token) return;
  syncing = true;
  try {
    fs.mkdirSync(MOUNT_DIR, { recursive: true });
    const prevIndex = readJsonSafe(SYNC_INDEX_FILE) || {};
    const localMap = walkLocalFiles(MOUNT_DIR);

    // 1. Push newly added or modified local files to Hugging Face PC dataset
    for (const [rel, meta] of Object.entries(localMap)) {
      if (meta.size > 150 * 1024 * 1024) continue;
      const prev = prevIndex[rel];
      if (!prev || prev.size !== meta.size || prev.mtimeMs !== meta.mtimeMs) {
        const buf = fs.readFileSync(meta.full);
        const ok = await uploadLfsIfNeeded(
          sess.pcRepoId,
          sess.token,
          rel,
          buf,
          `Sync ${rel} from PC`
        );
        if (ok) {
          prevIndex[rel] = { size: meta.size, mtimeMs: meta.mtimeMs };
        }
      }
    }

    // 2. Delete files on HF PC dataset that were deleted locally from X:\
    for (const oldRel of Object.keys({ ...prevIndex })) {
      if (!localMap[oldRel]) {
        const ok = await hfCommitOps(
          sess.pcRepoId,
          sess.token,
          [{ key: 'deletedFile', value: { path: oldRel } }],
          `Delete ${oldRel} from PC`
        );
        if (ok) delete prevIndex[oldRel];
      }
    }

    // 3. Pull any new remote files added to PC dataset from Phone/Web
    const treeRes = await fetch(`${HF_BASE}/api/datasets/${sess.pcRepoId}/tree/main?recursive=true`, {
      headers: { Authorization: `Bearer ${sess.token}` },
    });
    if (treeRes.ok) {
      const tree = await treeRes.json();
      if (Array.isArray(tree)) {
        for (const item of tree) {
          if (!item || item.type !== 'file' || !item.path || item.path.startsWith('.')) continue;
          if (!localMap[item.path] && !prevIndex[item.path] && Number(item.size || 0) <= 100 * 1024 * 1024) {
            const encoded = item.path.split('/').map(encodeURIComponent).join('/');
            const dl = await fetch(`${HF_BASE}/datasets/${sess.pcRepoId}/resolve/main/${encoded}`, {
              headers: { Authorization: `Bearer ${sess.token}` },
            });
            if (dl.ok) {
              const targetFile = path.join(MOUNT_DIR, ...item.path.split('/'));
              fs.mkdirSync(path.dirname(targetFile), { recursive: true });
              const arr = Buffer.from(await dl.arrayBuffer());
              fs.writeFileSync(targetFile, arr);
              const st = fs.statSync(targetFile);
              prevIndex[item.path] = { size: st.size, mtimeMs: Math.floor(st.mtimeMs) };
            }
          }
        }
      }
    }

    writeJsonSafe(SYNC_INDEX_FILE, prevIndex);
  } catch {} finally {
    syncing = false;
  }
}

async function startDaemon() {
  writeJsonSafe(PID_FILE, { pid: process.pid, startedAt: new Date().toISOString() });
  let tick = 0;

  while (true) {
    const sess = readJsonSafe(SESSION_FILE);
    if (!sess || !sess.deviceId || !sess.token) {
      process.exit(0);
    }

    if (tick % 4 === 0) {
      ensureMounted(sess.drive || 'X');
    }

    // Fast 3.5s edge heartbeat for instant remote uninstall from Phone
    try {
      const hbRes = await fetch(`${GATEWAY}/pc/device/heartbeat`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ deviceId: sess.deviceId }),
      });
      if (hbRes.ok) {
        const hb = await hbRes.json();
        if (hb && hb.action === 'uninstall') {
          await performSelfUninstall(sess);
          return;
        }
      }
    } catch {}

    // Secondary check against .pc_devices.json every ~21s
    if (tick % 6 === 3 && sess.vaultRepoId) {
      try {
        const raw = await hfReadText(sess.vaultRepoId, sess.token, '.pc_devices.json');
        if (raw) {
          const parsed = JSON.parse(raw);
          const list = Array.isArray(parsed.devices) ? parsed.devices : [];
          const me = list.find((d) => d && d.deviceId === sess.deviceId);
          if (!me || me.status === 'uninstall') {
            await performSelfUninstall(sess);
            return;
          }
        }
      } catch {}
    }

    // Two-way X:\ <-> HF PC dataset sync every ~10.5s
    if (tick % 3 === 0) {
      await runSyncPass(sess);
    }

    tick += 1;
    await new Promise((r) => setTimeout(r, 3500));
  }
}

if (require.main === module) {
  startDaemon().catch(() => process.exit(1));
}

module.exports = { runSyncPass, unmountDrive, ensureMounted, performSelfUninstall };
