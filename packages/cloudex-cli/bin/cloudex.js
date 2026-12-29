#!/usr/bin/env node
'use strict';

const fs = require('fs');
const path = require('path');
const os = require('os');
const dns = require('dns');
const crypto = require('crypto');
const readline = require('readline');
const { spawn, execFileSync } = require('child_process');

try { dns.setDefaultResultOrder('ipv4first'); } catch {}

const GATEWAY = 'https://cloudex.bytex.work';
const HF_BASE = 'https://huggingface.co';
const VERSION = '2.0.2';
const IS_WIN = process.platform === 'win32';
const BASE_DIR = IS_WIN
  ? path.join(process.env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local'), 'CloudeX')
  : path.join(os.homedir(), '.cloudex');
const HOME_CFG_DIR = path.join(os.homedir(), '.cloudex');
const SESSION_FILE = path.join(BASE_DIR, 'session.json');
const LEGACY_CFG_FILE = path.join(HOME_CFG_DIR, 'pc_config.json');
const PID_FILE = path.join(BASE_DIR, 'daemon.pid');
const MOUNT_DIR = path.join(BASE_DIR, 'Mount');
const INSTALLED_CLI_PATH = path.join(BASE_DIR, 'cloudex.js');
const INSTALLED_DAEMON_PATH = path.join(BASE_DIR, 'daemon.js');

const c = {
  reset: '\x1b[0m',
  bold: '\x1b[1m',
  cyan: '\x1b[36m',
  green: '\x1b[32m',
  yellow: '\x1b[33m',
  red: '\x1b[31m',
  gray: '\x1b[90m',
};

function readJsonSafe(file) {
  try {
    if (!fs.existsSync(file)) return null;
    return JSON.parse(fs.readFileSync(file, 'utf8'));
  } catch {
    return null;
  }
}

function writeJsonSafe(file, obj) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, JSON.stringify(obj, null, 2), 'utf8');
}

function stopExistingDaemon() {
  const info = readJsonSafe(PID_FILE);
  if (info?.pid) {
    try { process.kill(Number(info.pid)); } catch {}
  }
  try { if (fs.existsSync(PID_FILE)) fs.unlinkSync(PID_FILE); } catch {}
}

function installLocalRuntime() {
  fs.mkdirSync(BASE_DIR, { recursive: true });
  fs.mkdirSync(MOUNT_DIR, { recursive: true });
  try {
    fs.copyFileSync(__filename, INSTALLED_CLI_PATH);
    const srcDaemon = path.join(__dirname, 'daemon.js');
    if (fs.existsSync(srcDaemon)) {
      fs.copyFileSync(srcDaemon, INSTALLED_DAEMON_PATH);
    }
  } catch {}

  if (IS_WIN) {
    const cmdPath = path.join(BASE_DIR, 'cloudex.cmd');
    const cmdBody = `@echo off\r\n"${process.execPath}" "${INSTALLED_CLI_PATH}" %*\r\n`;
    try { fs.writeFileSync(cmdPath, cmdBody, 'ascii'); } catch {}

    try {
      const curPath = execFileSync(
        'powershell.exe',
        ['-NoProfile', '-Command', '[Environment]::GetEnvironmentVariable("Path", "User")'],
        { encoding: 'utf8', windowsHide: true }
      ).trim();
      if (!curPath.toLowerCase().includes(BASE_DIR.toLowerCase())) {
        const nextPath = curPath ? `${curPath};${BASE_DIR}` : BASE_DIR;
        execFileSync(
          'powershell.exe',
          ['-NoProfile', '-Command', `[Environment]::SetEnvironmentVariable("Path", ${JSON.stringify(nextPath)}, "User")`],
          { windowsHide: true, stdio: 'ignore' }
        );
      }
    } catch {}

    try {
      execFileSync(
        'reg.exe',
        [
          'add',
          'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Run',
          '/v',
          'CloudeXPC',
          '/t',
          'REG_SZ',
          '/d',
          `"${process.execPath}" "${INSTALLED_DAEMON_PATH}"`,
          '/f',
        ],
        { windowsHide: true, stdio: 'ignore' }
      );
    } catch {}
  }
}

function mountVirtualDrive(drive = 'X') {
  if (!IS_WIN) return String(drive || 'X').toUpperCase();
  const preferred = String(drive || 'X').replace(/[^A-Za-z]/g, '').toUpperCase() || 'X';
  fs.mkdirSync(MOUNT_DIR, { recursive: true });
  const candidates = [preferred, 'Y', 'Z', 'W'].filter((v, i, a) => a.indexOf(v) === i);
  let mountedLetter = preferred;
  for (const letter of candidates) {
    try {
      execFileSync('subst.exe', [`${letter}:`, '/D'], { windowsHide: true, stdio: 'ignore' });
    } catch {}
    try {
      execFileSync('subst.exe', [`${letter}:`, MOUNT_DIR], { windowsHide: true, stdio: 'ignore' });
      mountedLetter = letter;
      break;
    } catch {}
  }
  try {
    execFileSync(
      'reg.exe',
      [
        'add',
        `HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\MountPoints2\\##${mountedLetter}`,
        '/v',
        '_LabelFromReg',
        '/t',
        'REG_SZ',
        '/d',
        'CloudeX PC',
        '/f',
      ],
      { windowsHide: true, stdio: 'ignore' }
    );
  } catch {}
  return mountedLetter;
}

function unmountVirtualDrive(drive = 'X') {
  if (!IS_WIN) return;
  const letter = String(drive || 'X').replace(/[^A-Za-z]/g, '').toUpperCase() || 'X';
  try {
    execFileSync('subst.exe', [`${letter}:`, '/D'], { windowsHide: true, stdio: 'ignore' });
  } catch {}
}

function launchDetachedDaemon() {
  stopExistingDaemon();
  const daemonScript = fs.existsSync(INSTALLED_DAEMON_PATH)
    ? INSTALLED_DAEMON_PATH
    : path.join(__dirname, 'daemon.js');
  if (!fs.existsSync(daemonScript)) return;
  const child = spawn(process.execPath, [daemonScript], {
    detached: true,
    windowsHide: true,
    stdio: 'ignore',
  });
  child.unref();
}

function openBrowserUrl(url) {
  try {
    if (IS_WIN) {
      spawn('cmd.exe', ['/c', 'start', '', url], { windowsHide: true, detached: true, stdio: 'ignore' }).unref();
    } else if (process.platform === 'darwin') {
      spawn('open', [url], { detached: true, stdio: 'ignore' }).unref();
    } else {
      spawn('xdg-open', [url], { detached: true, stdio: 'ignore' }).unref();
    }
  } catch {}
}

function askQuestion(rl, promptText) {
  return new Promise((resolve) => {
    rl.question(promptText, (ans) => resolve(String(ans || '').trim()));
  });
}

function askHidden(promptText) {
  return new Promise((resolve) => {
    if (!process.stdin.isTTY) {
      const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
      rl.question(promptText, (ans) => {
        rl.close();
        resolve(String(ans || '').trim());
      });
      return;
    }
    process.stdout.write(promptText);
    const stdin = process.stdin;
    const wasRaw = stdin.isRaw;
    stdin.setRawMode(true);
    stdin.resume();
    let buf = '';
    function onData(chunk) {
      const str = chunk.toString('utf8');
      for (const ch of str) {
        if (ch === '\r' || ch === '\n') {
          stdin.setRawMode(Boolean(wasRaw));
          stdin.removeListener('data', onData);
          process.stdout.write('\n');
          resolve(buf.trim());
          return;
        }
        if (ch === '\u0003') {
          process.stdout.write('\n');
          process.exit(130);
        }
        if (ch === '\u007f' || ch === '\b') {
          if (buf.length > 0) {
            buf = buf.slice(0, -1);
            process.stdout.write('\b \b');
          }
        } else if (ch >= ' ') {
          buf += ch;
          process.stdout.write('*');
        }
      }
    }
    stdin.on('data', onData);
  });
}

function newOpaqueDatasetName() {
  return 'd' + crypto.randomBytes(8).toString('hex').slice(0, 15);
}

async function hfJson(method, url, token, body) {
  const res = await fetch(url, {
    method,
    headers: {
      Authorization: `Bearer ${token}`,
      Accept: 'application/json',
      ...(body ? { 'Content-Type': 'application/json' } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!res.ok) {
    const txt = await res.text().catch(() => '');
    throw new Error(`Hugging Face HTTP ${res.status}: ${txt.slice(0, 140)}`);
  }
  return res.json();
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

async function hfUploadText(repoId, token, relPath, content, summary) {
  const lines = [
    JSON.stringify({ key: 'header', value: { summary } }),
    JSON.stringify({
      key: 'file',
      value: {
        path: relPath,
        encoding: 'base64',
        content: Buffer.from(content, 'utf8').toString('base64'),
      },
    }),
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

async function ensureThreeDatasets(token, hintPhone = '', hintPc = '', hintVault = '') {
  const whoami = await hfJson('GET', `${HF_BASE}/api/whoami-v2`, token);
  const username = String(whoami?.name || '').trim();
  if (!username) throw new Error('Invalid Hugging Face API key.');

  if (hintPhone && hintPc && hintVault && hintPhone.toLowerCase() !== 'im222/cloudex') {
    return { username, phoneRepoId: hintPhone, pcRepoId: hintPc, vaultRepoId: hintVault };
  }

  const datasets = await hfJson('GET', `${HF_BASE}/api/datasets?author=${encodeURIComponent(username)}&limit=100`, token);
  const list = Array.isArray(datasets) ? datasets : [];

  // 1. Check .cloud_registry.json in any private dataset
  for (const ds of list) {
    if (ds?.private && ds?.id) {
      const raw = await hfReadText(ds.id, token, '.cloud_registry.json');
      if (raw) {
        try {
          const reg = JSON.parse(raw);
          if (reg.phoneRepoId && reg.pcRepoId && reg.vaultRepoId) {
            return {
              username,
              phoneRepoId: reg.phoneRepoId,
              pcRepoId: reg.pcRepoId,
              vaultRepoId: reg.vaultRepoId,
            };
          }
        } catch {}
      }
    }
  }

  // 2. Auto-detect opaque random d[0-9a-f]{15} datasets on this HF account
  const opaquePattern = /^[^/]+\/d[0-9a-f]{14,16}$/i;
  const privates = list.filter((d) => d?.private && opaquePattern.test(d.id || ''));
  const publics = list.filter((d) => !d?.private && opaquePattern.test(d.id || ''));

  let vaultRepoId = hintVault || (privates[0]?.id || '');
  let phoneRepoId = (hintPhone && hintPhone.toLowerCase() !== 'im222/cloudex') ? hintPhone : '';
  let pcRepoId = hintPc || '';

  for (const pub of publics) {
    if (!phoneRepoId && pub.id !== pcRepoId) phoneRepoId = pub.id;
    else if (!pcRepoId && pub.id !== phoneRepoId) pcRepoId = pub.id;
  }

  if (!phoneRepoId) {
    const n = newOpaqueDatasetName();
    await hfJson('POST', `${HF_BASE}/api/repos/create`, token, { type: 'dataset', name: n, private: false });
    phoneRepoId = `${username}/${n}`;
  }
  if (!pcRepoId) {
    const n = newOpaqueDatasetName();
    await hfJson('POST', `${HF_BASE}/api/repos/create`, token, { type: 'dataset', name: n, private: false });
    pcRepoId = `${username}/${n}`;
  }
  if (!vaultRepoId) {
    const n = newOpaqueDatasetName();
    await hfJson('POST', `${HF_BASE}/api/repos/create`, token, { type: 'dataset', name: n, private: true });
    vaultRepoId = `${username}/${n}`;
  }

  const registry = JSON.stringify(
    {
      version: 1,
      username,
      phoneRepoId,
      pcRepoId,
      vaultRepoId,
      createdAt: new Date().toISOString(),
    },
    null,
    2
  );
  await hfUploadText(vaultRepoId, token, '.cloud_registry.json', registry, 'Sync CloudeX storage registry').catch(() => {});

  return { username, phoneRepoId, pcRepoId, vaultRepoId };
}

async function registerPcDevice(vaultRepoId, token, deviceId, drive) {
  let devices = [];
  const raw = await hfReadText(vaultRepoId, token, '.pc_devices.json');
  if (raw) {
    try {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed.devices)) {
        devices = parsed.devices.filter(
          (d) => d && d.deviceId !== deviceId && d.name !== os.hostname()
        );
      }
    } catch {}
  }
  devices.push({
    deviceId,
    name: os.hostname(),
    drive: `${drive}:\\`,
    status: 'active',
    connectedAt: new Date().toISOString(),
  });
  const payload = JSON.stringify(
    {
      version: 1,
      updatedAt: new Date().toISOString(),
      devices,
    },
    null,
    2
  );
  let ok = await hfUploadText(vaultRepoId, token, '.pc_devices.json', payload, `Register PC ${os.hostname()}`);
  if (!ok) {
    await new Promise((r) => setTimeout(r, 1500));
    ok = await hfUploadText(vaultRepoId, token, '.pc_devices.json', payload, `Register PC ${os.hostname()}`);
  }
  if (!ok) {
    console.log(`${c.yellow}Warning: Could not register device in ${vaultRepoId}/.pc_devices.json right now (will retry in background).${c.reset}`);
  }
}

async function finalizeLogin(authResult, driveLetter = 'X') {
  let token = String(authResult.hfToken || '').trim();
  if (!token) {
    console.log(`\n${c.yellow}Signed in as ${authResult.displayName || authResult.email}.${c.reset}`);
    console.log(`${c.gray}No Hugging Face storage key was bound on this account yet. Paste it once to bind:${c.reset}`);
    token = await askHidden('Hugging Face API Key (hf_...): ');
    if (!token) {
      console.log(`${c.red}Hugging Face API key is required.${c.reset}`);
      process.exit(1);
    }
  } else {
    console.log(
      `\n${c.green}Signed in as ${authResult.displayName || authResult.email}.${c.reset} ` +
      `${c.cyan}Bound Hugging Face storage key detected automatically.${c.reset}`
    );
  }

  process.stdout.write(`${c.gray}Auto-discovering your 3 CloudeX datasets...${c.reset}\n`);
  const repos = await ensureThreeDatasets(
    token,
    authResult.phoneRepoId || '',
    authResult.pcRepoId || '',
    authResult.vaultRepoId || ''
  );

  if (authResult.idToken) {
    await fetch(`${GATEWAY}/pc/save-key`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${authResult.idToken}`,
      },
      body: JSON.stringify({
        idToken: authResult.idToken,
        cloudexId: authResult.cloudexId || authResult.uid || '',
        email: authResult.email || '',
        hfToken: token,
        phoneRepoId: repos.phoneRepoId,
        pcRepoId: repos.pcRepoId,
        vaultRepoId: repos.vaultRepoId,
      }),
    }).catch(() => {});
  }

  const prevSess = readJsonSafe(SESSION_FILE);
  const deviceId =
    prevSess?.deviceId && String(prevSess.deviceId).startsWith(os.hostname())
      ? prevSess.deviceId
      : `${os.hostname()}-${crypto.randomBytes(4).toString('hex')}`;

  installLocalRuntime();
  await registerPcDevice(repos.vaultRepoId, token, deviceId, driveLetter);

  const sessionObj = {
    email: authResult.email || '',
    displayName: authResult.displayName || repos.username,
    cloudexId: authResult.cloudexId || authResult.uid || '',
    username: repos.username,
    token,
    phoneRepoId: repos.phoneRepoId,
    pcRepoId: repos.pcRepoId,
    vaultRepoId: repos.vaultRepoId,
    deviceId,
    deviceName: os.hostname(),
    drive: driveLetter,
    linkedAt: new Date().toISOString(),
  };
  writeJsonSafe(SESSION_FILE, sessionObj);
  writeJsonSafe(LEGACY_CFG_FILE, sessionObj);

  mountVirtualDrive(driveLetter);

  try {
    const { runSyncPass } = require('./daemon.js');
    process.stdout.write(`${c.gray}Syncing files to ${driveLetter}:\\...${c.reset}\n`);
    await runSyncPass(sessionObj);
  } catch {}

  launchDetachedDaemon();

  console.log(`\n${c.green}${c.bold}CloudeX PC Connected!${c.reset}`);
  console.log(`  Account      : ${sessionObj.displayName}${sessionObj.email ? ` (${sessionObj.email})` : ''}`);
  console.log(`  Cloud Drive  : ${c.green}${driveLetter}:\\ (CloudeX PC)${c.reset}`);
  console.log(`  PC Dataset   : ${c.cyan}${repos.pcRepoId}${c.reset}`);
  console.log(`  Phone Dataset: ${c.gray}${repos.phoneRepoId}${c.reset}`);
  console.log(`  Vault Dataset: ${c.gray}${repos.vaultRepoId}${c.reset}`);
  console.log(`\n${c.gray}Commands: cloudex status | cloudex sync | cloudex uninstall (or npx cx-pc)${c.reset}\n`);
  process.exit(0);
}

async function runLogin() {
  console.log(`\n${c.cyan}${c.bold}CloudeX PC Cloud Disk v${VERSION}${c.reset}`);
  console.log(`${c.gray}Sign in with the account bound in your CloudeX mobile app.${c.reset}\n`);

  console.log(`  ${c.cyan}[1]${c.reset} Approve from CloudeX Phone App (6-Digit Pair Code)`);
  console.log(`  ${c.cyan}[2]${c.reset} Google Sign-In (opens browser for bound Google account)`);
  console.log(`  ${c.cyan}[3]${c.reset} Email or Username + Password`);
  console.log(`  ${c.cyan}[4]${c.reset} Bound Phone Number (6-Digit SMS/App OTP)\n`);

  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  const choice = (await askQuestion(rl, 'Select sign-in method [1-4, Enter=1]: ')) || '1';

  if (choice === '1') {
    rl.close();
    process.stdout.write(`\n${c.gray}Generating 6-digit pair code...${c.reset}\n`);
    let pairSession = null;
    try {
      const pRes = await fetch(`${GATEWAY}/pc/pair/start`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ deviceName: os.hostname(), os: process.platform }),
        signal: AbortSignal.timeout(15000),
      });
      if (pRes.ok) {
        const pJson = await pRes.json();
        if (pJson?.ok && pJson.code) pairSession = pJson;
      }
    } catch (e) {
      console.log(`${c.red}Network error starting pair session: ${e?.message || e}${c.reset}`);
      process.exit(1);
    }

    if (!pairSession) {
      console.log(`${c.red}Could not start pair session. Check your internet connection.${c.reset}`);
      process.exit(1);
    }

    const formattedCode = `${pairSession.code.slice(0, 3)}-${pairSession.code.slice(3)}`;
    console.log(`\n  ${c.bold}6-Digit App Pair Code:${c.reset}  ${c.green}${c.bold}${formattedCode}${c.reset}`);
    console.log(`  ${c.gray}Open CloudeX App -> PC -> enter ${pairSession.code} and tap Connect PC.${c.reset}\n`);
    console.log(`${c.cyan}Waiting for approval from your phone...${c.reset}`);

    const deadline = Date.now() + 10 * 60 * 1000;
    while (Date.now() < deadline) {
      await new Promise((r) => setTimeout(r, 1500));
      try {
        const r = await fetch(`${GATEWAY}/pc/pair/poll`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ code: pairSession.code, pairSecret: pairSession.pairSecret }),
          signal: AbortSignal.timeout(12000),
        });
        if (r.status === 404 || r.status === 410) {
          console.log(`${c.red}Pair code expired. Run npx cx-pc again.${c.reset}`);
          process.exit(1);
        }
        if (!r.ok) continue;
        const data = await r.json();
        if (data?.ok && data.status === 'approved') {
          console.log(`\n${c.green}Approved from CloudeX Phone App!${c.reset}`);
          await finalizeLogin(data, 'X');
          return;
        }
      } catch {}
    }
    console.log(`${c.red}Pair code timed out. Run npx cx-pc again.${c.reset}`);
    process.exit(1);
  }

  if (choice === '2') {
    rl.close();
    const gSessionId = `pcg_${crypto.randomBytes(12).toString('hex')}`;
    const gUrl = `${GATEWAY}/auth/google?session=${gSessionId}`;
    console.log(`\n${c.cyan}Opening Google Sign-In in your browser...${c.reset}`);
    console.log(`${c.gray}If it does not open automatically, visit:${c.reset}\n  ${gUrl}\n`);
    openBrowserUrl(gUrl);

    const deadline = Date.now() + 5 * 60 * 1000;
    let consecutiveErrors = 0;
    while (Date.now() < deadline) {
      await new Promise((r) => setTimeout(r, 1600));
      try {
        const exRes = await fetch(`${GATEWAY}/pc/google-exchange`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ sessionId: gSessionId }),
          signal: AbortSignal.timeout(15000),
        });
        const exData = await exRes.json().catch(() => ({}));
        if (!exRes.ok) {
          consecutiveErrors += 1;
          if (exData?.error && (exRes.status === 401 || consecutiveErrors >= 3)) {
            console.log(`${c.red}Google Sign-In failed: ${exData.error}${c.reset}`);
            process.exit(1);
          }
          continue;
        }
        consecutiveErrors = 0;
        if (exData?.pending) continue;
        if (exData?.ok) {
          await finalizeLogin(exData, 'X');
          return;
        }
      } catch {}
    }
    console.log(`${c.red}Google Sign-In timed out.${c.reset}`);
    process.exit(1);
  }

  if (choice === '3') {
    const identifier = await askQuestion(rl, 'CloudeX Email or Username: ');
    rl.close();
    if (!identifier) {
      console.log(`${c.red}Email or username cannot be empty.${c.reset}`);
      process.exit(1);
    }
    const password = await askHidden('Password: ');
    if (!password) {
      console.log(`${c.red}Password cannot be empty.${c.reset}`);
      process.exit(1);
    }
    console.log(`${c.gray}Verifying bound CloudeX account...${c.reset}`);
    const loginRes = await fetch(`${GATEWAY}/pc/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ identifier, email: identifier, password }),
    });
    const loginData = await loginRes.json().catch(() => ({}));
    if (!loginRes.ok || !loginData.ok) {
      console.log(`${c.red}${loginData.error || 'Sign-in failed.'}${c.reset}`);
      process.exit(1);
    }
    await finalizeLogin(loginData, 'X');
    return;
  }

  if (choice === '4') {
    const phone = await askQuestion(rl, 'Bound Phone Number (with country code, e.g. +60123456789): ');
    if (!phone) {
      rl.close();
      console.log(`${c.red}Phone number cannot be empty.${c.reset}`);
      process.exit(1);
    }
    const sendRes = await fetch(`${GATEWAY}/auth/phone/send-otp`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ phoneNumber: phone }),
    });
    const sendData = await sendRes.json().catch(() => ({}));
    if (!sendRes.ok || !sendData.ok) {
      rl.close();
      console.log(`${c.red}${sendData.error || 'Failed to send verification code.'}${c.reset}`);
      process.exit(1);
    }
    if (sendData.otpCode) {
      console.log(`${c.yellow}Verification Code: ${sendData.otpCode}${c.reset}`);
    } else {
      console.log(`${c.green}${sendData.message || 'Verification code sent.'}${c.reset}`);
    }
    const otp = await askQuestion(rl, '6-Digit Verification Code: ');
    rl.close();
    const verRes = await fetch(`${GATEWAY}/pc/phone-login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ phoneNumber: phone, otpCode: otp }),
    });
    const verData = await verRes.json().catch(() => ({}));
    if (!verRes.ok || !verData.ok) {
      console.log(`${c.red}${verData.error || 'Invalid verification code.'}${c.reset}`);
      process.exit(1);
    }
    await finalizeLogin(verData, 'X');
    return;
  }

  rl.close();
  console.log(`${c.red}Invalid selection.${c.reset}`);
  process.exit(1);
}

function runStatus() {
  const sess = readJsonSafe(SESSION_FILE) || readJsonSafe(LEGACY_CFG_FILE);
  if (!sess) {
    console.log(`${c.yellow}CloudeX PC is not linked yet. Run: npx cloudex-cli login${c.reset}`);
    return;
  }
  console.log(`\n${c.green}${c.bold}CloudeX PC Link: CONNECTED${c.reset}`);
  console.log(`  Device       : ${sess.deviceName || os.hostname()} (${sess.deviceId || 'local'})`);
  console.log(`  Account      : ${sess.displayName || sess.username}${sess.email ? ` (${sess.email})` : ''}`);
  console.log(`  Cloud Drive  : ${sess.drive || 'X'}:\\`);
  console.log(`  PC Dataset   : ${sess.pcRepoId || '-'}`);
  console.log(`  Phone Dataset: ${sess.phoneRepoId || '-'}`);
  console.log(`  Vault Dataset: ${sess.vaultRepoId || '-'}\n`);
}

async function runManualSync() {
  const sess = readJsonSafe(SESSION_FILE);
  if (!sess) {
    console.log(`${c.yellow}CloudeX PC is not linked yet. Run: npx cloudex-cli login${c.reset}`);
    return;
  }
  const { runSyncPass, ensureMounted } = require('./daemon.js');
  ensureMounted(sess.drive || 'X');
  console.log(`${c.cyan}Syncing ${sess.drive || 'X'}:\\ with ${sess.pcRepoId}...${c.reset}`);
  await runSyncPass(sess);
  console.log(`${c.green}Sync complete.${c.reset}`);
}

async function runLogout(fullUninstall) {
  const sess = readJsonSafe(SESSION_FILE) || readJsonSafe(LEGACY_CFG_FILE);
  stopExistingDaemon();
  unmountVirtualDrive(sess?.drive || 'X');
  if (fullUninstall) {
    const { performSelfUninstall } = require('./daemon.js');
    console.log(`${c.green}CloudeX PC Cloud Disk unmounted and uninstalled cleanly.${c.reset}`);
    await performSelfUninstall(sess);
    return;
  }
  try { if (fs.existsSync(SESSION_FILE)) fs.unlinkSync(SESSION_FILE); } catch {}
  try { if (fs.existsSync(LEGACY_CFG_FILE)) fs.unlinkSync(LEGACY_CFG_FILE); } catch {}
  console.log(`${c.yellow}Logged out and unmounted ${sess?.drive || 'X'}:\\.${c.reset}`);
}

function printHelp() {
  console.log(`
${c.cyan}${c.bold}CloudeX PC CLI v${VERSION}${c.reset}
Usage:
  npx cx-pc            Sign in with bound CloudeX App account & mount X:\\
  cloudex status       Show linked account, datasets & drive status
  cloudex sync         Sync X:\\ files with your PC Cloud Dataset immediately
  cloudex switch       Switch to a different CloudeX account
  cloudex logout       Unlink this PC & unmount X:\\
  cloudex uninstall    Remove CloudeX PC drive, background daemon & local files
`);
}

const cmd = (process.argv[2] || 'login').toLowerCase();
(async () => {
  switch (cmd) {
    case 'login':
    case 'link':
    case 'init':
      await runLogin();
      break;
    case 'switch':
      await runLogout(false);
      await runLogin();
      break;
    case 'status':
      runStatus();
      break;
    case 'sync':
      await runManualSync();
      break;
    case 'logout':
      await runLogout(false);
      break;
    case 'uninstall':
      await runLogout(true);
      break;
    case '-h':
    case '--help':
    case 'help':
    default:
      printHelp();
      break;
  }
})().catch((err) => {
  console.error(`${c.red}CloudeX PC error: ${err?.message || err}${c.reset}`);
  process.exit(1);
});
