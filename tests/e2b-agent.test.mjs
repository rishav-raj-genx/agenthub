import test from 'node:test';
import assert from 'node:assert/strict';
import { AGENTS, buildRunArgv, parseAgentArgs } from '../scripts/e2b-agent.mjs';
import { parseArgs } from '../scripts/e2b-run.mjs';

test('requires owner, a safe branch and a task or command', () => {
  assert.throws(() => parseAgentArgs(['--branch', 'x', '--task', 't']), /owner/);
  assert.throws(() => parseAgentArgs(['--owner', 'p', '--branch', 'a..b', '--task', 't']), /branch/);
  assert.throws(() => parseAgentArgs(['--owner', 'p', '--branch', 'x']), /task/);
  assert.throws(() => parseAgentArgs(['--owner', 'p', '--branch', 'x', '--agent', 'command']), /--cmd/);
  assert.throws(() => parseAgentArgs(['--owner', 'p', '--branch', 'x', '--agent', 'nope', '--task', 't']), /agent/);
});

test('claude run keeps the real key out of the box: placeholder env plus secret injection', () => {
  const o = parseAgentArgs(['--owner', 'p', '--branch', 'fix/x', '--task', 'do it', '--run', 'r1', '--out', 'out']);
  const { argv } = buildRunArgv(o, 'abc123');
  const parsed = parseArgs(argv);
  assert.equal(parsed.template, 'claude');
  assert.deepEqual(parsed.inject, [['api.anthropic.com', 'x-api-key', 'anthropic-api-key']]);
  assert.deepEqual(parsed['allow-out'], ['api.anthropic.com']);
  assert.deepEqual(parsed.env, ['E2B_TASK', 'ANTHROPIC_API_KEY']);
  assert.match(parsed.command, /--dangerously-skip-permissions -p "\$E2B_TASK"/);
  assert.match(parsed.command, /git bundle create -q \/home\/user\/out.bundle 'abc123'\.\.'fix\/x'/);
  assert.equal(parsed.get[0][0], '/home/user/out.bundle');
  assert.ok(!argv.join(' ').includes('do it'), 'the task text travels as an environment value, not an argument');
});

test('command agent needs no secret and no template', () => {
  const o = parseAgentArgs(['--owner', 'p', '--branch', 'b', '--agent', 'command', '--cmd', 'echo hi > f', '--out', 'out']);
  const parsed = parseArgs(buildRunArgv(o, 'rev').argv);
  assert.equal(parsed.template, undefined);
  assert.deepEqual(parsed.env, []);
  assert.deepEqual(parsed.inject, []);
  assert.ok(AGENTS.codex.inject.length === 1);
});
