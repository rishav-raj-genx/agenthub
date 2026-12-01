#!/usr/bin/env node
// Run a command against a committed revision in a disposable E2B Linux sandbox.
// Modes: single job (default) and fan-out (--fanout <jobs.json>): N jobs on N boxes.
import { execFileSync } from 'node:child_process';
import { createHash, randomBytes } from 'node:crypto';
import { createReadStream, existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const SDK = '2.67.1';
const quote = (s) => `'${s.split("'").join("'\"'\"'")}'`;
const NAME = /^[A-Za-z_][A-Za-z0-9_]*$/;
const LABEL = /^[a-z0-9][a-z0-9-]*$/;
const REPEAT = ['put', 'get', 'tar', 'env', 'inject', 'allow-out'];
const VALUE = ['owner', 'repo', 'template', 'script', 'run', 'ref', 'cpu', 'memory', 'retries', 'fanout', 'concurrency', 'minutes'];

function pair(key, value) {
  const at = value.lastIndexOf('=');
  if (at < 1 || at === value.length - 1) throw new Error(`--${key} needs <from>=<to>`);
  return [value.slice(0, at), value.slice(at + 1)];
}

export function parseArgs(argv) {
  const cut = argv.indexOf('--');
  const options = { repo: '.', minutes: 60, retries: 3, concurrency: 8, ref: 'HEAD', put: [], get: [], tar: [], env: [], inject: [], 'allow-out': [], command: '' };
  const head = cut < 0 ? argv : argv.slice(0, cut);
  const words = cut < 0 ? [] : argv.slice(cut + 1);
  options.command = words.length === 1 ? words[0] : words.map(quote).join(' ');
  for (let i = 0; i < head.length; i += 2) {
    const key = head[i].replace(/^--/, '');
    if (key === 'archive') { options.archive = true; i--; continue; }
    const value = head[i + 1];
    if (!head[i].startsWith('--') || value === undefined) throw new Error(`unexpected argument ${head[i]}`);
    if (key === 'put' || key === 'get' || key === 'tar') options[key].push(pair(key, value));
    else if (key === 'env') {
      if (!NAME.test(value)) throw new Error('--env needs a variable name, never a value');
      options.env.push(value);
    } else if (key === 'inject') {
      // <host>:<header>=<e2b secret name>; the secret is filled outside the box.
      const [target, secret] = pair(key, value);
      const colon = target.indexOf(':');
      if (colon < 1 || colon === target.length - 1) throw new Error('--inject needs <host>:<header>=<secret>');
      options.inject.push([target.slice(0, colon), target.slice(colon + 1), secret]);
    } else if (key === 'allow-out') options['allow-out'].push(value);
    else if (VALUE.includes(key)) options[key] = value;
    else throw new Error(`unknown option --${key}`);
  }
  for (const [key, max, min] of [['minutes', 1440, 0], ['retries', 10, -1], ['concurrency', 100, 0]]) {
    options[key] = Number(options[key]);
    if (!Number.isFinite(options[key]) || options[key] <= min || options[key] > max) throw new Error(`--${key} must be above ${min} and at most ${max}`);
  }
  for (const key of ['cpu', 'memory']) {
    if (options[key] !== undefined && !(Number(options[key]) > 0)) throw new Error(`--${key} must be a positive number`);
    if (options[key] !== undefined) options[key] = Number(options[key]);
  }
  if (!LABEL.test(options.owner || '')) throw new Error('--owner <project> is required');
  if (options.run !== undefined && !LABEL.test(options.run)) throw new Error('--run must be lowercase letters, digits and hyphens');
  if (options.fanout) {
    if (options.script || options.command.trim()) throw new Error('--fanout takes its commands from the jobs file');
  } else {
    if (options.script && options.command.trim()) throw new Error('give --script or a command after --, not both');
    if (!options.script && !options.command.trim()) throw new Error('a command or --script is required');
  }
  return options;
}

// jobs file: an array, or {"jobs": [...]}, of {name, command | script, get?, put?, tar?}
export function planFanout(spec, base) {
  const jobs = Array.isArray(spec) ? spec : spec?.jobs;
  if (!Array.isArray(jobs) || jobs.length === 0) throw new Error('fanout file needs a non-empty jobs list');
  const seen = new Set();
  return jobs.map((job, index) => {
    const name = job.name ?? `j${index + 1}`;
    if (!LABEL.test(name) || seen.has(name)) throw new Error(`fanout job name "${name}" must be unique lowercase letters, digits and hyphens`);
    seen.add(name);
    if (!job.command && !job.script) throw new Error(`fanout job ${name} needs a command or script`);
    const toPairs = (list = []) => list.map((entry) => (typeof entry === 'string' ? pair('fanout', entry) : entry));
    return {
      ...base, fanout: undefined, name,
      command: job.command ?? '', script: job.script,
      put: [...base.put, ...toPairs(job.put)], get: [...base.get, ...toPairs(job.get)], tar: [...base.tar, ...toPairs(job.tar)],
      run: `${base.run}-${name}`.slice(0, 63),
    };
  });
}

// Run fn over items with at most `limit` in flight; results keep input order.
export async function pool(items, limit, fn) {
  const results = new Array(items.length);
  let next = 0;
  const worker = async () => { while (next < items.length) { const at = next++; results[at] = await fn(items[at], at); } };
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, worker));
  return results;
}

// Creates are spaced so a plan with a creation rate of 1 per second (Hobby) is not throttled.
export function createGate(spacingMs, now = Date.now, sleep = (ms) => new Promise((r) => setTimeout(r, ms))) {
  let last = -Infinity;
  return async () => {
    const at = Math.max(now(), last + spacingMs);
    const wait = at - now();
    last = at;
    if (wait > 0) await sleep(wait);
  };
}

function loadSdk() {
  let root = join(process.env.LOCALAPPDATA || tmpdir(), 'AgentHub');
  if (existsSync(root)) root = realpathSync(root);
  root = join(root, 'e2b', `sdk-${SDK}`);
  if (!existsSync(join(root, 'node_modules', 'e2b', 'package.json'))) {
    mkdirSync(root, { recursive: true });
    writeFileSync(join(root, 'package.json'), '{"private":true}\n');
    const npm = process.platform === 'win32' ? ['cmd.exe', ['/d', '/s', '/c', 'npm']] : ['npm', []];
    execFileSync(npm[0], [...npm[1], 'install', '--no-audit', '--no-fund', '--silent', `e2b@${SDK}`], { cwd: root, stdio: ['ignore', 'ignore', 'inherit'], windowsHide: true });
  }
  return createRequire(pathToFileURL(join(root, 'package.json')))('e2b');
}

export async function runCommand(box, command, options = {}) {
  try { return await box.commands.run(command, options); }
  catch (error) {
    if (error.name === 'CommandExitError' && Number.isInteger(error.exitCode)) return error;
    throw error;
  }
}

// Download one file: hash on the box, read, compare, retry, then rename from .part.
export async function downloadVerified(box, from, to, retries = 3, pause = (ms) => new Promise((r) => setTimeout(r, ms))) {
  let failure;
  for (let attempt = 1; attempt <= retries; attempt++) {
    try {
      const remote = await runCommand(box, `sha256sum ${quote(from)}`);
      if (remote.exitCode !== 0) throw new Error(remote.stderr || 'remote file missing');
      const want = remote.stdout.trim().split(/\s+/)[0];
      const data = await box.files.read(from, { format: 'bytes' });
      const got = createHash('sha256').update(data).digest('hex');
      if (got !== want) throw new Error('download hash mismatch');
      const local = resolve(to);
      mkdirSync(dirname(local), { recursive: true });
      const part = `${local}.part`;
      try { writeFileSync(part, data); renameSync(part, local); } finally { rmSync(part, { force: true }); }
      return { from, to: local, sha256: got, bytes: data.length, attempt };
    } catch (error) {
      failure = error;
      if (attempt < retries) await pause(500 * attempt);
    }
  }
  throw new Error(`${from}: ${failure.message} (after ${retries} attempts)`);
}

export function sandboxOptions(options, Secret) {
  const created = {
    timeoutMs: Math.round(options.minutes * 60000),
    metadata: { owner: options.owner, run: options.run },
  };
  if (options.cpu) created.cpuCount = options.cpu;
  if (options.memory) created.memoryMB = options.memory;
  const network = {};
  if (options['allow-out'].length) network.allowOut = options['allow-out'];
  if (options.inject.length) {
    network.rules = {};
    for (const [host, header, secret] of options.inject) network.rules[host] = [{ transform: { headers: { [header]: Secret.fill(secret) } } }];
  }
  if (Object.keys(network).length) created.network = network;
  return created;
}

export function commandEnvs(options, source = process.env) {
  const envs = {};
  for (const name of options.env) {
    if (source[name] === undefined || source[name] === '') throw new Error(`--env ${name}: not set on this machine`);
    envs[name] = source[name];
  }
  return envs;
}

function prefixed(write, name) {
  if (!name) return (data) => write(data);
  return (data) => write(String(data).replace(/^(?=.)/gm, `[${name}] `));
}

// Checkout inside the box. A bundle of HEAD clones directly; a bundle of another ref carries no HEAD, so fetch its refs.
export function setupCommandFor(options, revision) {
  if (options.archive) return 'mkdir -p /home/user/repo && tar -xf /home/user/src.tar -C /home/user/repo';
  const repo = '/home/user/repo';
  const get = options.ref === 'HEAD'
    ? `git clone -q /home/user/src.bundle ${repo}`
    : `git init -q ${repo} && git -C ${repo} fetch -q /home/user/src.bundle '+refs/*:refs/bundle/*'`;
  return `${get} && git -C ${repo} checkout -q ${quote(revision)} && git -C ${repo} rev-parse HEAD`;
}

const live = new Set();

// One tar per directory, shared by every job. Windows bsdtar reads "C:" as a path; GNU tar needs --force-local.
function packDirectory(source, dir) {
  source.packed ??= new Map();
  if (!source.packed.has(dir)) {
    const archive = join(source.temp, `put-${source.packed.size}.tar`);
    const exe = process.platform === 'win32' ? join(process.env.SystemRoot || 'C:\\Windows', 'System32', 'tar.exe') : 'tar';
    execFileSync(exe, ['-cf', archive, '-C', dir, '.'], { windowsHide: true });
    source.packed.set(dir, archive);
  }
  return source.packed.get(dir);
}

async function runJob(sdk, options, source, gate, label) {
  const { Sandbox, Secret } = sdk;
  const command = (options.script ? readFileSync(resolve(options.script), 'utf8') : options.command).replace(/\r\n/g, '\n');
  const envs = commandEnvs(options);
  const created = sandboxOptions(options, Secret);
  const log = prefixed((d) => process.stderr.write(d), label);
  let box;
  let creation;
  const state = { code: 2, downloads: [], sandboxId: null };
  try {
    await gate();
    creation = options.template ? Sandbox.create(options.template, created) : Sandbox.create(created);
    box = await creation;
    live.add(box);
    state.sandboxId = box.sandboxId;
    log(`E2B sandbox ${box.sandboxId}, run ${options.run}, revision ${source.revision.slice(0, 12)}, limit ${options.minutes} minutes\n`);
    await box.files.write(source.remote, createReadStream(source.file));
    for (const [from, to] of options.put) await box.files.write(to, createReadStream(resolve(from)));
    let n = 0;
    for (const [dir, to] of options.tar) {
      n++;
      const archive = packDirectory(source, resolve(dir));
      await box.files.write(`/home/user/put-${n}.tar`, createReadStream(archive));
      const unpacked = await runCommand(box, `mkdir -p ${quote(to)} && tar -xf /home/user/put-${n}.tar -C ${quote(to)}`);
      if (unpacked.exitCode !== 0) throw new Error(`--tar ${dir}: ${unpacked.stderr}`);
    }
    const setupCommand = setupCommandFor(options, source.revision);
    const setup = await runCommand(box, setupCommand);
    if (setup.exitCode !== 0 || (!options.archive && setup.stdout.trim().split('\n').pop() !== source.revision)) throw new Error(`checkout failed: ${setup.stderr || setup.stdout}`);
    await box.files.write('/home/user/command.sh', `export TERM=dumb\ncd /home/user/repo\n${command}\n`);
    const result = await runCommand(box, 'bash /home/user/command.sh', {
      timeoutMs: Math.round(options.minutes * 60000),
      envs: { ...envs, E2B_SANDBOX_ID: box.sandboxId, E2B_SOURCE_REVISION: source.revision, E2B_RUN: options.run },
      onStdout: prefixed((d) => process.stdout.write(d), label),
      onStderr: prefixed((d) => process.stderr.write(d), label),
    });
    state.code = result.exitCode;
    for (const [from, to] of options.get) {
      try { state.downloads.push(await downloadVerified(box, from, to, options.retries)); }
      catch (error) { state.code ||= 1; log(`${error.message}\n`); }
    }
  } catch (error) {
    state.code = state.code === 0 ? 1 : (state.code || 2);
    log(`${error.message}\n`);
  } finally {
    // The box is released only after every download was verified or given up on.
    if (!box && creation) { try { box = await creation; } catch { /* nothing to clean up */ } }
    if (box) { live.delete(box); try { await box.kill(); } catch (error) { log(`Sandbox cleanup failed: ${error.message}\n`); } }
  }
  return state;
}

export async function main(argv) {
  const options = parseArgs(argv);
  if (!process.env.E2B_API_KEY) throw new Error('E2B_API_KEY is not set');
  options.run ??= `${options.owner}-${new Date().toISOString().slice(0, 10).replaceAll('-', '')}-${randomBytes(3).toString('hex')}`.slice(0, 63);
  const repo = resolve(options.repo);
  const git = (...args) => execFileSync('git', ['-C', repo, ...args], { encoding: 'utf8', windowsHide: true }).trim();
  const revision = git('rev-parse', options.ref);
  if (options.ref === 'HEAD' && git('status', '--porcelain')) process.stderr.write('Working tree changes are not sent.\n');
  const jobs = options.fanout ? planFanout(JSON.parse(readFileSync(resolve(options.fanout), 'utf8')), options) : [options];
  const temp = mkdtempSync(join(tmpdir(), 'e2b-run-'));
  const source = { temp, revision, file: join(temp, options.archive ? 'src.tar' : 'src.bundle'), remote: options.archive ? '/home/user/src.tar' : '/home/user/src.bundle' };
  let stopping = false;
  const stop = async () => {
    if (stopping) return;
    stopping = true;
    process.stderr.write('Interrupted: killing running sandboxes.\n');
    await Promise.allSettled([...live].map((box) => box.kill()));
    process.exit(130);
  };
  for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP']) process.on(signal, stop);
  try {
    if (options.archive) git('archive', '--format=tar', `--output=${source.file}`, revision);
    else git('bundle', 'create', '-q', source.file, options.ref === 'HEAD' ? 'HEAD' : options.ref);
    const sdk = loadSdk();
    const gate = createGate(jobs.length > 1 ? 1100 : 0);
    const states = await pool(jobs, options.concurrency, (job) => (stopping ? { code: 130, downloads: [] } : runJob(sdk, job, source, gate, jobs.length > 1 ? job.name : '')));
    if (jobs.length > 1) {
      const summary = states.map((s, i) => ({ job: jobs[i].name, exit: s.code, sandbox: s.sandboxId, downloads: s.downloads.map((d) => ({ to: d.to, sha256: d.sha256, bytes: d.bytes })) }));
      process.stderr.write(`FANOUT ${JSON.stringify({ run: options.run, revision, jobs: summary })}\n`);
    }
    return stopping ? 130 : Math.max(...states.map((s) => s.code));
  } finally {
    rmSync(temp, { recursive: true, force: true });
    for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP']) process.off(signal, stop);
  }
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) {
  main(process.argv.slice(2)).then((code) => { process.exitCode = code; }, (error) => { process.stderr.write(`${error.message}\n`); process.exitCode = 2; });
}
