import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const lanes = JSON.parse(readFileSync(join(root, 'registry', 'fleet-profile.json'), 'utf8')).computeLanes;

test('E2B is first, Daytona second, local last', () => {
  assert.deepEqual(lanes.order, ['e2b', 'daytona', 'local']);
});

test('local guard rail is recorded', () => {
  assert.equal(lanes.guardRail.localFileHeavyAgentsMax, 2);
  assert.ok(lanes.guardRail.minFreeRamGb >= 6);
  assert.ok(lanes.guardRail.maxNonpagedPoolGb <= 4);
  assert.equal(lanes.guardRail.stdinInterpreters, false);
});

test('runner files named in the registry exist', () => {
  for (const key of ['e2b', 'e2bBranchHandoff', 'daytonaFallback']) assert.ok(existsSync(join(root, lanes.runner[key])), lanes.runner[key]);
});

test('a lane is only marked proven with a proof; unproven lanes use null, never true', () => {
  for (const [name, w] of Object.entries(lanes.workloads)) {
    if (w.proven === true) assert.ok(w.proof, `${name} is proven without a proof`);
    if (w.proven === null) assert.ok(w.note || w.blocker || w.fallback, `${name} is unproven without a reason`);
    assert.ok(w.proven === true || w.proven === null || w.proven === undefined, `${name}: proven must be true or null`);
  }
});

test('macOS and production deploys are never routed to E2B', () => {
  assert.equal(lanes.workloads.macosIosBuilds.e2b, false);
  assert.equal(lanes.workloads.productionDeploys.e2b, false);
});
