#!/usr/bin/env node
// Hand a task to a coding agent running in an E2B sandbox and get a branch back.
// The PC sends a git bundle of committed work, the agent commits inside the box, and the
// commits return as a hash-checked bundle that is fetched into a local branch. Nothing heavy
// runs here and no GitHub token enters the box. Pushing stays a PC-side step.
import { execFileSync } from 'node:child_process';
import { mkdirSync, realpathSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { main as runSandbox } from './e2b-run.mjs';

const quote = (s) => `'${s.split("'").join("'\"'\"'")}'`;
const BRANCH = /^[A-Za-z0-9][A-Za-z0-9._/-]{0,100}$/;

// Agent command lines. claude and codex need an E2B secret created once by the owner
// (anthropic-api-key / openai-api-key); the real key never enters the box.
export const AGENTS = {
  claude: { template: 'claude', inject: ['api.anthropic.com:x-api-key=anthropic-api-key'], placeholderEnv: 'ANTHROPIC_API_KEY', run: 'claude --dangerously-skip-permissions -p "$E2B_TASK"' },
  codex: { template: 'codex', inject: ['api.openai.com:authorization=openai-api-key'], placeholderEnv: 'OPENAI_API_KEY', run: 'codex exec --dangerously-bypass-approvals-and-sandbox --skip-git-repo-check "$E2B_TASK"' },
  command: { template: undefined, inject: [], placeholderEnv: undefined, run: undefined },
};

export function parseAgentArgs(argv) {
  const o = { agent: 'claude', repo: '.', minutes: 60, out: undefined };
  for (let i = 0; i < argv.length; i += 2) {
    const key = argv[i].replace(/^--/, '');
    const value = argv[i + 1];
    if (!argv[i].startsWith('--') || value === undefined) throw new Error(`unexpected argument ${argv[i]}`);
    if (!['owner', 'task', 'branch', 'agent', 'repo', 'template', 'minutes', 'out', 'cmd', 'run', 'cpu', 'memory'].includes(key)) throw new Error(`unknown option --${key}`);
    o[key] = value;
  }
  if (!o.owner) throw new Error('--owner <project> is required');
  if (!o.branch || !BRANCH.test(o.branch) || o.branch.includes('..')) throw new Error('--branch <name> is required (letters, digits, . _ / -)');
  if (!AGENTS[o.agent]) throw new Error(`--agent must be one of ${Object.keys(AGENTS).join(', ')}`);
  if (o.agent === 'command' && !o.cmd) throw new Error('--agent command needs --cmd "<shell command>"');
  if (o.agent !== 'command' && !o.task) throw new Error('--task "<prompt>" is required');
  return o;
}

export function buildRunArgv(o, revision) {
  const agent = AGENTS[o.agent];
  const out = resolve(o.out ?? join(process.env.LOCALAPPDATA ?? '.', 'AgentHub', 'tmp', 'e2b-agent'));
  const bundle = join(out, `${o.branch.replaceAll('/', '_')}.bundle`);
  const work = o.agent === 'command' ? o.cmd : agent.run;
  const script = [
    'set -u',
    'git config user.name "e2b-agent" && git config user.email "e2b-agent@users.noreply.github.com"',
    `git checkout -q -b ${quote(o.branch)}`,
    work,
    'status=$?',
    'git add -A && (git diff --cached --quiet || git commit -q -m "E2B agent changes")',
    `git bundle create -q /home/user/out.bundle ${quote(revision)}..${quote(o.branch)} || { echo "agent made no commits"; exit 3; }`,
    'exit $status',
  ].join('\n');
  const argv = ['--owner', o.owner, '--repo', resolve(o.repo), '--minutes', String(o.minutes), '--get', `/home/user/out.bundle=${bundle}`];
  if (o.run) argv.push('--run', o.run);
  if (o.cpu) argv.push('--cpu', o.cpu);
  if (o.memory) argv.push('--memory', o.memory);
  const template = o.template ?? agent.template;
  if (template) argv.push('--template', template);
  for (const rule of agent.inject) argv.push('--inject', rule, '--allow-out', rule.split(':')[0]);
  if (o.agent !== 'command') argv.push('--env', 'E2B_TASK');
  if (agent.placeholderEnv) argv.push('--env', agent.placeholderEnv);
  argv.push('--', script);
  return { argv, bundle };
}

export async function main(argv) {
  const o = parseAgentArgs(argv);
  const repo = resolve(o.repo);
  const revision = execFileSync('git', ['-C', repo, 'rev-parse', 'HEAD'], { encoding: 'utf8', windowsHide: true }).trim();
  const { argv: runArgv, bundle } = buildRunArgv(o, revision);
  mkdirSync(dirname(bundle), { recursive: true });
  const agent = AGENTS[o.agent];
  if (o.task) process.env.E2B_TASK = o.task;
  if (agent.placeholderEnv) process.env[agent.placeholderEnv] = 'placeholder';
  const code = await runSandbox(runArgv);
  let returned = false;
  try {
    execFileSync('git', ['-C', repo, 'bundle', 'verify', bundle], { stdio: 'ignore', windowsHide: true });
    execFileSync('git', ['-C', repo, 'fetch', '-q', bundle, `refs/heads/${o.branch}:refs/heads/${o.branch}`], { stdio: 'inherit', windowsHide: true });
    returned = true;
  } catch { /* no usable bundle: the agent made no commits or the download failed */ }
  process.stderr.write(returned
    ? `Branch ${o.branch} fetched from the sandbox (base ${revision.slice(0, 12)}). Review it, then push: git push origin ${o.branch}\n`
    : `No branch returned (sandbox exit ${code}).\n`);
  return returned ? (code === 3 ? 0 : code) : (code || 3);
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) {
  main(process.argv.slice(2)).then((code) => { process.exitCode = code; }, (error) => { process.stderr.write(`${error.message}\n`); process.exitCode = 2; });
}
