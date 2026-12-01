import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { commandEnvs, setupCommandFor, createGate, downloadVerified, parseArgs, planFanout, pool, runCommand, sandboxOptions } from '../scripts/e2b-run.mjs';

test('parses commands, file transfers and rejects invalid lifetimes', () => {
  const options = parseArgs(['--owner', 'project', '--minutes', '5', '--put', 'local=/tmp/in', '--get', '/tmp/out=local', '--', 'echo', 'hello world']);
  assert.equal(options.command, "'echo' 'hello world'");
  assert.deepEqual(options.put, [['local', '/tmp/in']]);
  assert.deepEqual(options.get, [['/tmp/out', 'local']]);
  assert.equal(parseArgs(['--archive', '--owner', 'project', '--', 'true']).archive, true);
  assert.throws(() => parseArgs(['--owner', 'project', '--minutes', 'NaN', '--', 'true']));
  assert.throws(() => parseArgs(['--owner', 'project', '--script', 'run.sh', '--', 'true']));
});

test('parses sizing, labels, tar upload, env names and secret injection', () => {
  const o = parseArgs(['--owner', 'p', '--cpu', '8', '--memory', '8192', '--run', 'r-1', '--ref', 'dev', '--tar', 'dir=/home/user/in', '--env', 'API_TOKEN', '--inject', 'api.example.com:x-api-key=my-secret', '--allow-out', 'api.example.com', '--', 'true']);
  assert.equal(o.cpu, 8);
  assert.equal(o.memory, 8192);
  assert.equal(o.run, 'r-1');
  assert.equal(o.ref, 'dev');
  assert.deepEqual(o.tar, [['dir', '/home/user/in']]);
  assert.deepEqual(o.env, ['API_TOKEN']);
  assert.deepEqual(o.inject, [['api.example.com', 'x-api-key', 'my-secret']]);
  assert.throws(() => parseArgs(['--owner', 'p', '--env', 'TOKEN=abc', '--', 'true']), /never a value/);
  assert.throws(() => parseArgs(['--owner', 'p', '--run', 'Bad Run', '--', 'true']));
  assert.throws(() => parseArgs(['--owner', 'p', '--cpu', '0', '--', 'true']));
});

test('sandbox options carry owner and run labels, sizing and injected secrets by reference', () => {
  const o = parseArgs(['--owner', 'p', '--run', 'r1', '--cpu', '8', '--memory', '8192', '--minutes', '2', '--inject', 'api.example.com:x-api-key=s1', '--allow-out', 'api.example.com', '--', 'true']);
  const made = sandboxOptions(o, { fill: (name) => `{{secret:${name}}}` });
  assert.deepEqual(made.metadata, { owner: 'p', run: 'r1' });
  assert.equal(made.timeoutMs, 120000);
  assert.equal(made.cpuCount, 8);
  assert.equal(made.memoryMB, 8192);
  assert.deepEqual(made.network.allowOut, ['api.example.com']);
  assert.equal(made.network.rules['api.example.com'][0].transform.headers['x-api-key'], '{{secret:s1}}');
  const plain = sandboxOptions(parseArgs(['--owner', 'p', '--run', 'r1', '--', 'true']), {});
  assert.equal(plain.network, undefined);
  assert.equal(plain.cpuCount, undefined);
});

test('named environment values come from this machine and are never taken from arguments', () => {
  const o = parseArgs(['--owner', 'p', '--env', 'A_KEY', '--', 'true']);
  assert.deepEqual(commandEnvs(o, { A_KEY: 'value' }), { A_KEY: 'value' });
  assert.throws(() => commandEnvs(o, {}), /A_KEY: not set/);
});

test('fanout plans one labelled job per entry and rejects bad specs', () => {
  const base = parseArgs(['--owner', 'p', '--run', 'run1', '--fanout', 'jobs.json', '--get', '/x=y']);
  const jobs = planFanout({ jobs: [{ name: 'a', command: 'echo a', get: ['/a=out/a'] }, { command: 'echo b' }] }, base);
  assert.deepEqual(jobs.map((j) => j.run), ['run1-a', 'run1-j2']);
  assert.deepEqual(jobs[0].get, [['/x', 'y'], ['/a', 'out/a']]);
  assert.throws(() => planFanout([], base));
  assert.throws(() => planFanout([{ name: 'a', command: 'x' }, { name: 'a', command: 'y' }], base), /unique/);
  assert.throws(() => planFanout([{ name: 'a' }], base), /command or script/);
  assert.throws(() => parseArgs(['--owner', 'p', '--fanout', 'j.json', '--', 'true']));
});

test('pool respects the concurrency limit and keeps order', async () => {
  let running = 0;
  let peak = 0;
  const out = await pool([1, 2, 3, 4, 5, 6], 2, async (n) => { running++; peak = Math.max(peak, running); await new Promise((r) => setTimeout(r, 5)); running--; return n * 2; });
  assert.deepEqual(out, [2, 4, 6, 8, 10, 12]);
  assert.equal(peak, 2);
});

test('create gate spaces creations', async () => {
  let t = 0;
  const waits = [];
  const gate = createGate(1000, () => t, async (ms) => { waits.push(ms); t += ms; });
  await gate(); await gate(); await gate();
  assert.deepEqual(waits, [1000, 1000]);
});

test('checkout command depends on the ref and archive mode', () => {
  const head = setupCommandFor(parseArgs(['--owner', 'p', '--', 'true']), 'abc');
  assert.ok(head.includes("git clone -q /home/user/src.bundle"));
  const ref = setupCommandFor(parseArgs(['--owner', 'p', '--ref', 'origin/main', '--', 'true']), 'abc');
  assert.match(ref, /git init -q/);
  assert.ok(ref.includes("fetch -q /home/user/src.bundle"));
  assert.match(setupCommandFor(parseArgs(['--owner', 'p', '--archive', '--', 'true']), 'abc'), /tar -xf/);
});

test('preserves command exit errors and surfaces transport failures', async () => {
  const failure = Object.assign(new Error('failed'), { name: 'CommandExitError', exitCode: 7 });
  assert.equal((await runCommand({ commands: { run: async () => { throw failure; } } }, 'false')).exitCode, 7);
  await assert.rejects(runCommand({ commands: { run: async () => { throw new Error('network'); } } }, 'true'), /network/);
});

test('download retries, verifies the checksum and only then renames', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'e2b-dl-'));
  try {
    const data = Buffer.from('hello');
    const sha = (await import('node:crypto')).createHash('sha256').update(data).digest('hex');
    let reads = 0;
    const box = {
      commands: { run: async () => ({ exitCode: 0, stdout: `${sha}  file\n`, stderr: '' }) },
      files: { read: async () => { reads++; return reads === 1 ? Buffer.from('xxxxx') : data; } },
    };
    const target = join(dir, 'out', 'f.bin');
    const r = await downloadVerified(box, '/f', target, 3, async () => {});
    assert.equal(r.attempt, 2);
    assert.equal(r.sha256, sha);
    assert.equal(readFileSync(target, 'utf8'), 'hello');
    const bad = { commands: box.commands, files: { read: async () => Buffer.from('zz') } };
    await assert.rejects(downloadVerified(bad, '/f', join(dir, 'never'), 2, async () => {}), /hash mismatch.*2 attempts/);
  } finally { rmSync(dir, { recursive: true, force: true }); }
});
