import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { downloadArtifacts, shouldPause } from '../skills/dispatch/e2b-session.mjs';

test('partial export can be retried without replacing a different destination', async () => {
  const root = mkdtempSync(join(tmpdir(), 'agenthub-export-test-'));
  try {
    const files = { '/a': Buffer.from('first'), '/b': Buffer.from('second') };
    const box = {
      commands: { run: async command => {
        const name = command.match(/'([^']+)'/)[1];
        return { exitCode: 0, stdout: `${createHash('sha256').update(files[name]).digest('hex')}  ${name}` };
      } },
      files: { read: async name => files[name] },
    };
    const first = join(root, 'first');
    const collision = join(root, 'collision');
    const second = join(root, 'second');
    writeFileSync(collision, 'existing');
    await assert.rejects(downloadArtifacts(box, [['/a', first], ['/b', collision]]), /already exists/);
    assert.equal(readFileSync(first, 'utf8'), 'first');
    assert.equal(readFileSync(collision, 'utf8'), 'existing');
    assert.equal(shouldPause({ finish: true }, false), true);
    await downloadArtifacts(box, [['/a', first], ['/b', second]]);
    assert.equal(readFileSync(second, 'utf8'), 'second');
    assert.equal(shouldPause({ finish: true }, true), false);
  } finally { rmSync(root, { recursive: true, force: true }); }
});

// Exercise the real CLI and SDK loading path using a synthetic cached SDK.
// No provider key, package installation or network access is involved.
function sessionFixture(t) {
  const root = mkdtempSync(join(tmpdir(), 'agenthub-session-test-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const repo = join(root, 'repo');
  const runtime = join(root, 'runtime');
  const sdkRoot = join(runtime, 'AgentHub', 'e2b', 'sdk-2.67.1');
  const sdkPackage = join(sdkRoot, 'node_modules', 'e2b');
  const callsPath = join(root, 'sdk-calls.jsonl');
  mkdirSync(repo);
  mkdirSync(sdkPackage, { recursive: true });
  writeFileSync(join(sdkRoot, 'package.json'), '{"private":true}\n');
  writeFileSync(join(sdkPackage, 'package.json'), '{"name":"e2b","version":"2.67.1","main":"index.cjs"}\n');
  writeFileSync(join(sdkPackage, 'index.cjs'), `
const { appendFileSync } = require('node:fs');
const record = value => appendFileSync(process.env.E2B_TEST_CALLS, JSON.stringify(value) + '\\n');
exports.Sandbox = {
  create: async (template, options) => {
    record({ method: 'create', template, options });
    return {
      sandboxId: 'synthetic-sandbox',
      files: { write: async (_path, stream) => { for await (const _chunk of stream) {} } },
      commands: { run: async () => ({ exitCode: 0, stdout: options.metadata.revision + '\\n' }) },
      pause: async () => { record({ method: 'pause' }); return true; },
      kill: async () => { record({ method: 'kill-created' }); return true; },
    };
  },
  getInfo: async id => {
    record({ method: 'getInfo', id });
    return { metadata: { owner: 'test', run: 'fixture', revision: 'synthetic-revision' } };
  },
  kill: async id => { record({ method: 'kill', id }); return true; },
};
`);
  const env = {
    ...Object.fromEntries(['PATH', 'Path', 'PATHEXT', 'SystemRoot', 'WINDIR', 'TEMP', 'TMP', 'TMPDIR']
      .filter(key => process.env[key] !== undefined).map(key => [key, process.env[key]])),
    LOCALAPPDATA: runtime,
    E2B_API_KEY: 'synthetic-test-only',
    E2B_TEST_CALLS: callsPath,
    GIT_CONFIG_NOSYSTEM: '1',
    GIT_CONFIG_GLOBAL: join(root, 'no-global-git-config'),
  };
  const git = (...args) => execFileSync('git', ['-C', repo, ...args], { encoding: 'utf8', env, windowsHide: true });
  git('init', '-q');
  writeFileSync(join(repo, 'fixture.txt'), 'synthetic source\n');
  git('add', 'fixture.txt');
  git('-c', 'user.name=AgentHub Test', '-c', 'user.email=fixture@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '-qm', 'synthetic fixture');
  const revision = git('rev-parse', 'HEAD').trim();
  const run = args => {
    rmSync(callsPath, { force: true });
    return spawnSync(process.execPath, [fileURLToPath(new URL('../skills/dispatch/e2b-session.mjs', import.meta.url)), ...args], {
      env, encoding: 'utf8', windowsHide: true, timeout: 10000,
    });
  };
  return {
    revision,
    run,
    start: extra => run(['start', '--owner', 'test', '--run', 'fixture', '--repo', repo, '--template', 'synthetic-template', '--minutes', '20', '--pause', ...extra]),
    calls: () => existsSync(callsPath) ? readFileSync(callsPath, 'utf8').trim().split('\n').map(line => JSON.parse(line)) : [],
  };
}

test('new session sends a 24-hour paused retention to SDK create and reports it', t => {
  const fixture = sessionFixture(t);
  const result = fixture.start([]);
  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(fixture.calls(), [
    {
      method: 'create', template: 'synthetic-template',
      options: {
        timeoutMs: 1200000,
        lifecycle: { onTimeout: 'kill', pausedRetentionMs: 86400000 },
        metadata: { owner: 'test', run: 'fixture', revision: fixture.revision },
      },
    },
    { method: 'pause' },
  ]);
  const receipt = JSON.parse(result.stdout);
  assert.equal(receipt.state, 'paused');
  assert.equal(receipt.pausedRetentionMs, 86400000);
});

test('explicit retention reaches SDK create at both allowed boundaries', t => {
  const fixture = sessionFixture(t);
  for (const [hours, milliseconds] of [['1', 3600000], ['168', 604800000]]) {
    const result = fixture.start(['--paused-retention-hours', hours]);
    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(fixture.calls()[0].options.lifecycle, { onTimeout: 'kill', pausedRetentionMs: milliseconds });
    assert.equal(JSON.parse(result.stdout).pausedRetentionMs, milliseconds);
  }
});

test('invalid paused retention is rejected before any provider operation', t => {
  const fixture = sessionFixture(t);
  for (const value of ['0', '-1', '0.5', '1.5', '169', 'NaN', 'Infinity', '24hours', '']) {
    const result = fixture.start(['--paused-retention-hours', value]);
    assert.equal(result.status, 2, `accepted ${JSON.stringify(value)}: ${result.stderr}`);
    assert.match(result.stderr, /--paused-retention-hours must be a whole number from 1 to 168/);
    assert.deepEqual(fixture.calls(), []);
  }
});

test('retention flag cannot mutate existing sessions', t => {
  const fixture = sessionFixture(t);
  for (const action of ['run', 'export', 'finish']) {
    const result = fixture.run([action, '--owner', 'test', '--run', 'fixture', '--id', 'existing-session', '--paused-retention-hours', '24']);
    assert.equal(result.status, 2, result.stderr);
    assert.match(result.stderr, /--paused-retention-hours is only valid for start/);
    assert.deepEqual(fixture.calls(), []);
  }
});

test('finishing an existing session preserves its existing provider calls', t => {
  const fixture = sessionFixture(t);
  const result = fixture.run(['finish', '--owner', 'test', '--run', 'fixture', '--id', 'existing-session']);
  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(fixture.calls(), [
    { method: 'getInfo', id: 'existing-session' },
    { method: 'kill', id: 'existing-session' },
  ]);
});
