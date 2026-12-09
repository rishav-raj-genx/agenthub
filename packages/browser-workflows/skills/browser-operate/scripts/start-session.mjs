#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

function blocked(code, reason) {
  return { status: 'BLOCKED', code, reason, side_effects: 'none' };
}

function parseArgs(argv) {
  const opts = {};
  for (let i = 0; i < argv.length; i++) {
    const t = argv[i];
    if (t === '--profile' || t === '--routing' || t === '--scope' || t === '--instance-id') {
      opts[t.slice(2)] = argv[++i];
    }
  }
  return opts;
}

function resolveRoutingPath(explicitPath) {
  if (explicitPath) return explicitPath;
  if (process.env.AGENTHUB_BROWSER_ROUTING) return process.env.AGENTHUB_BROWSER_ROUTING;
  const overlay = process.env.AGENTHUB_OVERLAY;
  if (!overlay || overlay === 'off') return null;
  let stat;
  try { stat = fs.statSync(overlay); } catch { return null; }
  const candidates = stat.isDirectory()
    ? [path.join(overlay, 'guidance', 'fleet-browser', 'routing.json'), path.join(overlay, 'routing.json')]
    : [path.join(path.dirname(overlay), 'guidance', 'fleet-browser', 'routing.json')];
  return candidates.find((c) => fs.existsSync(c)) ?? null;
}

function resolveInstanceFromRouting(routingFile, selector) {
  const raw = JSON.parse(fs.readFileSync(routingFile, 'utf8').replace(/^\uFEFF/, ''));
  if (raw.schemaVersion !== undefined && raw.schemaVersion !== 1) {
    throw new Error(`Unsupported routing schemaVersion ${raw.schemaVersion}`);
  }
  const source = raw.profiles && typeof raw.profiles === 'object'
    ? raw.profiles
    : Object.fromEntries(Object.entries(raw).filter(([, v]) => v && typeof v === 'object' && (v.browse_id || v.instance_id)));
  const matches = Object.entries(source)
    .map(([key, v]) => ({ key, account: v.account ?? null, browseId: v.browse_id ?? null, instanceId: v.instance_id ?? null }))
    .filter((p) => [p.key, p.account, p.browseId, p.instanceId].filter(Boolean).includes(selector));
  if (matches.length !== 1) {
    return {
      ok: false,
      blocked: blocked(
        'UNBOUND_OR_MISMATCHED_PROFILE',
        matches.length === 0
          ? `Profile selector "${selector}" matches no bound profile in routing table.`
          : `Profile selector "${selector}" is ambiguous (${matches.map((m) => m.key).join(', ')}).`,
      ),
    };
  }
  if (!matches[0].instanceId) {
    return {
      ok: false,
      blocked: blocked('UNBOUND_OR_MISMATCHED_PROFILE', `Profile "${matches[0].key}" has no BrowserSkill instance_id binding.`),
    };
  }
  return { ok: true, profileKey: matches[0].key, instanceId: matches[0].instanceId };
}

function browserSkill(args) {
  const childEnv = { ...process.env, BSK_AUTO_START: '0' };
  delete childEnv.OPENCODE_BROWSER_ALLOW_FOREGROUND;
  const result = spawnSync('bsk', args, {
    encoding: 'utf8',
    timeout: 30_000,
    windowsHide: true,
    env: childEnv,
  });
  if (result.error) throw result.error;
  if (result.status !== 0) {
    throw new Error(result.stderr.trim() || result.stdout.trim() || `BrowserSkill exited with status ${result.status}`);
  }
  return JSON.parse(result.stdout);
}

const cli = parseArgs(process.argv.slice(2));
const selector = (cli.profile ?? process.env.AGENTHUB_BROWSER_PROFILE ?? '').trim();
const explicitInstanceId = (cli['instance-id'] ?? process.env.AGENTHUB_BROWSER_INSTANCE_ID ?? '').trim();
const scope = (cli.scope ?? process.env.AGENTHUB_BROWSER_SCOPE ?? '').trim();

try {
  let instanceId = explicitInstanceId;
  let profileKey = selector || 'explicit-instance';

  if (!instanceId) {
    if (!selector) {
      process.stdout.write(`${JSON.stringify(blocked('UNBOUND_OR_MISMATCHED_PROFILE', 'Explicit profile binding required: set AGENTHUB_BROWSER_PROFILE (or --profile) with AGENTHUB_OVERLAY / AGENTHUB_BROWSER_ROUTING. Never silently substitutes a default browser.'))}\n`);
      process.exitCode = 3;
    } else {
      const routingFile = resolveRoutingPath(cli.routing);
      if (!routingFile) {
        process.stdout.write(`${JSON.stringify(blocked('UNBOUND_OR_MISMATCHED_PROFILE', 'No browser routing table found (set AGENTHUB_OVERLAY, AGENTHUB_BROWSER_ROUTING, or --routing).'))}\n`);
        process.exitCode = 3;
      } else {
        const bound = resolveInstanceFromRouting(routingFile, selector);
        if (!bound.ok) {
          process.stdout.write(`${JSON.stringify(bound.blocked)}\n`);
          process.exitCode = 3;
        } else {
          instanceId = bound.instanceId;
          profileKey = bound.profileKey;
        }
      }
    }
  }

  if (instanceId) {
    const browsers = browserSkill(['browsers', '--json']);
    const matches = browsers.filter((b) =>
      b.instance_id === instanceId && !b.unresponsive && !b.version_skew);
    if (matches.length !== 1) {
      process.stdout.write(`${JSON.stringify(blocked('UNBOUND_OR_MISMATCHED_PROFILE', `Bound BrowserSkill instance "${instanceId}" (${profileKey}) is not connected or is unresponsive. Refusing to substitute another browser.`))}\n`);
      process.exitCode = 3;
    } else {
      const startArgs = [
        'session', 'start',
        '--browser', instanceId,
        '--no-focus',
        '--agent-name', 'AgentHub',
        '--project', 'Browser Workflows',
        '--json',
      ];
      if (scope) startArgs.push('--scope', scope);
      const result = browserSkill(startArgs);
      process.stdout.write(`${JSON.stringify(result)}\n`);
    }
  }
} catch (error) {
  process.stdout.write(`${JSON.stringify(blocked('BACKEND_UNAVAILABLE', `AgentHub browser session: ${error.message}`))}\n`);
  process.exitCode = 1;
}
