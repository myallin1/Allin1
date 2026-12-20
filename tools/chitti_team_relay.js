// Chitti Team Relay Coordinator — connects Chitti (phone) -> Antigravity (CTO)
// -> Codex (coder) -> Antigravity (re-audit) via `chitti_team_tasks`.
//
// Safe state machine:
//   queued -> cto_plan_ready -> approved -> codex_working -> needs_audit -> audit_done
//   Any active stage may transition to `failed` or `blocked`.
//   Coding (`codex_working`) is NEVER allowed without explicit `approved` state.
//
// Uses GOOGLE_APPLICATION_CREDENTIALS or --firebase-cli-account (no secrets in repo).
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const COLLECTION = 'chitti_team_tasks';

const ALLOWED_TRANSITIONS = Object.freeze({
  queued: ['cto_plan_ready', 'blocked', 'failed'],
  cto_plan_ready: ['approved', 'blocked', 'failed'],
  approved: ['codex_working', 'blocked', 'failed'],
  codex_working: ['needs_audit', 'blocked', 'failed'],
  needs_audit: ['audit_done', 'codex_working', 'blocked', 'failed'],
  audit_done: [],
  blocked: ['queued', 'cto_plan_ready', 'approved', 'failed'],
  failed: ['queued'],
});

function canTransition(fromStage, toStage) {
  const allowed = ALLOWED_TRANSITIONS[fromStage];
  if (!allowed) return false;
  return allowed.includes(toStage);
}

function buildTransitionUpdate(currentData, toStage, meta = {}) {
  const fromStage = currentData?.stage || 'queued';
  if (!canTransition(fromStage, toStage)) {
    throw new Error(`Invalid relay transition: ${fromStage} -> ${toStage}`);
  }
  if (toStage === 'codex_working' && fromStage === 'approved' && !currentData?.approvedBy) {
    throw new Error('Cannot start codex_working without approvedBy metadata');
  }
  const entry = {
    from: fromStage,
    to: toStage,
    by: meta.by || 'chitti_team_relay',
    note: meta.note || '',
    at: meta.at || new Date().toISOString(),
  };
  return {
    stage: toStage,
    updatedAt: entry.at,
    history: [...(Array.isArray(currentData?.history) ? currentData.history : []), entry],
    ...(meta.taskId ? {taskId: meta.taskId} : {}),
    ...(meta.bridgeTaskId ? {bridgeTaskId: meta.bridgeTaskId} : {}),
    ...(meta.issueNumber != null ? {issueNumber: meta.issueNumber} : {}),
    ...(meta.issueUrl ? {issueUrl: meta.issueUrl} : {}),
    ...(meta.planSummary ? {planSummary: meta.planSummary} : {}),
    ...(meta.prUrl ? {prUrl: meta.prUrl} : {}),
    ...(meta.auditVerdict ? {auditVerdict: meta.auditVerdict} : {}),
    ...(meta.auditSummary ? {auditSummary: meta.auditSummary} : {}),
    ...(meta.approvedBy ? {approvedBy: meta.approvedBy} : {}),
    ...(meta.lastError !== undefined ? {lastError: meta.lastError} : {}),
    ...(meta.retryCount != null ? {retryCount: meta.retryCount} : {}),
  };
}

async function handleRelayDocument(db, doc, deps = {}) {
  const data = doc.data() || {};
  const stage = data.stage || 'queued';
  const taskId = data.taskId || doc.id;
  const retryCount = Number(data.retryCount || 0);
  const createBridgeTask = deps.createBridgeTask;
  const createGithubIssue = deps.createGithubIssue;

  try {
    if (stage === 'queued') {
      let bridgeTaskId = data.bridgeTaskId || null;
      if (!bridgeTaskId && createBridgeTask) {
        bridgeTaskId = await createBridgeTask(db, {taskId, prompt: data.prompt || '', projectId: data.projectId || 'allin1'});
      }
      const update = buildTransitionUpdate(data, 'cto_plan_ready', {
        by: 'chitti_team_relay',
        note: bridgeTaskId ? `Queued Antigravity plan (${bridgeTaskId})` : 'Ready for CTO plan',
        taskId,
        bridgeTaskId,
        lastError: '',
      });
      await doc.ref.set(update, {merge: true});
      return {taskId, from: stage, to: 'cto_plan_ready', bridgeTaskId};
    }

    if (stage === 'approved') {
      if (!data.approvedBy) {
        return {taskId, skipped: true, reason: 'missing_approvedBy'};
      }
      let issueNumber = data.issueNumber ?? null;
      let issueUrl = data.issueUrl || null;
      if (!issueUrl && createGithubIssue) {
        const created = await createGithubIssue({
          taskId,
          title: `[chitti-codex] ${String(data.title || data.prompt || taskId).slice(0, 72)}`,
          body: [
            `[chitti-codex]`,
            `Task ID: ${taskId}`,
            `Approved by: ${data.approvedBy}`,
            ``,
            data.planSummary || data.prompt || 'Execute approved task from Chitti Team Relay.',
          ].join('\n'),
        });
        issueNumber = created?.number ?? null;
        issueUrl = created?.url || null;
      }
      const update = buildTransitionUpdate(data, 'codex_working', {
        by: 'chitti_team_relay',
        note: issueUrl ? `Handed off to Codex issue ${issueUrl}` : 'Handed off to Codex coder',
        taskId,
        issueNumber,
        issueUrl,
        lastError: '',
      });
      await doc.ref.set(update, {merge: true});
      return {taskId, from: stage, to: 'codex_working', issueNumber, issueUrl};
    }

    if (stage === 'codex_working' && data.prUrl) {
      const update = buildTransitionUpdate(data, 'needs_audit', {
        by: 'chitti_team_relay',
        note: `PR ready for CTO re-audit: ${data.prUrl}`,
        taskId,
        prUrl: data.prUrl,
        lastError: '',
      });
      await doc.ref.set(update, {merge: true});
      return {taskId, from: stage, to: 'needs_audit', prUrl: data.prUrl};
    }

    if (stage === 'needs_audit' && data.auditVerdict) {
      const summary = data.auditSummary || [
        `Task: ${taskId}`,
        `Verdict: ${data.auditVerdict}`,
        data.prUrl ? `PR: ${data.prUrl}` : 'PR: pending',
      ].join('\n');
      const update = buildTransitionUpdate(data, 'audit_done', {
        by: 'antigravity_cto',
        note: 'Re-audit completed',
        taskId,
        auditVerdict: data.auditVerdict,
        auditSummary: summary,
        lastError: '',
      });
      await doc.ref.set(update, {merge: true});
      return {taskId, from: stage, to: 'audit_done', auditVerdict: data.auditVerdict};
    }

    return {taskId, skipped: true, stage};
  } catch (err) {
    const message = String(err?.message || err);
    await doc.ref.set({
      lastError: message,
      retryCount: retryCount + 1,
      updatedAt: new Date().toISOString(),
    }, {merge: true});
    return {taskId, error: message, retryCount: retryCount + 1};
  }
}

function nextActionForTask(task) {
  switch (task?.stage) {
    case 'queued':
      return {actor: 'antigravity_cto', action: 'draft_plan', targetStage: 'cto_plan_ready'};
    case 'cto_plan_ready':
      return {actor: 'admin_owner', action: 'await_approval', targetStage: 'approved'};
    case 'approved':
      return {actor: 'codex_coder', action: 'implement_and_pr', targetStage: 'codex_working'};
    case 'codex_working':
      return {actor: 'codex_coder', action: 'wait_for_pr', targetStage: 'needs_audit'};
    case 'needs_audit':
      return {actor: 'antigravity_cto', action: 'reaudit_and_verify', targetStage: 'audit_done'};
    default:
      return null;
  }
}

function initCredential() {
  const admin = require('../functions/node_modules/firebase-admin');
  if (process.env.GOOGLE_APPLICATION_CREDENTIALS) {
    if (!fs.existsSync(process.env.GOOGLE_APPLICATION_CREDENTIALS)) {
      throw new Error('The configured credential file does not exist.');
    }
    return admin.credential.applicationDefault();
  }
  if (!process.argv.includes('--firebase-cli-account')) {
    throw new Error('Use GOOGLE_APPLICATION_CREDENTIALS or --firebase-cli-account.');
  }
  const cliRoot = 'C:/Users/nijja/AppData/Roaming/npm/node_modules/firebase-tools/lib/';
  const auth = require(cliRoot + 'auth');
  const api = require(cliRoot + 'api');
  const account = auth.findAccountByEmail('nammaguruai@gmail.com');
  if (!account?.tokens?.refresh_token) {
    throw new Error('Sign in to Firebase CLI with the project account first.');
  }
  const privateDir = fs.mkdtempSync(path.join(os.tmpdir(), 'chitti-relay-adc-'));
  const privateFile = path.join(privateDir, 'adc.json');
  fs.writeFileSync(privateFile, JSON.stringify({
    type: 'authorized_user',
    client_id: api.clientId(),
    client_secret: api.clientSecret(),
    refresh_token: account.tokens.refresh_token,
  }), {mode: 0o600});
  process.env.GOOGLE_APPLICATION_CREDENTIALS = privateFile;
  process.on('exit', () => {
    try { fs.unlinkSync(privateFile); fs.rmdirSync(privateDir); } catch (_) {}
  });
  return admin.credential.applicationDefault();
}

const {execFile} = require('node:child_process');

const PROJECT_PATHS = Object.freeze({
  allin1: 'C:\\Projects\\Allin1',
  vendor_assistant: 'C:\\Projects\\vendor_assistant',
  mobile_cctv: 'C:\\Projects\\mobile_cctv',
  dadcare_cctv: 'C:\\Projects\\dadcare_cctv',
});

async function defaultCreateBridgeTask(db, {taskId, prompt, projectId}) {
  const admin = require('../functions/node_modules/firebase-admin');
  const resolvedProjectId = PROJECT_PATHS[projectId] ? projectId : 'allin1';
  const ref = db.collection('antigravity_bridge_tasks').doc();
  await ref.set({
    prompt,
    projectId: resolvedProjectId,
    projectPath: PROJECT_PATHS[resolvedProjectId],
    relayTaskId: taskId,
    status: 'pending',
    phase: 'plan',
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  return ref.id;
}

function defaultCreateGithubIssue({title, body}) {
  return new Promise((resolve, reject) => {
    execFile(
      'gh',
      ['issue', 'create', '--repo', 'myallin1/Allin1', '--title', title, '--body', body],
      {encoding: 'utf8'},
      (err, stdout) => {
        if (err) return reject(err);
        const url = String(stdout || '').trim().split(/\r?\n/).pop() || '';
        const match = url.match(/\/issues\/(\d+)$/);
        resolve({number: match ? Number(match[1]) : null, url});
      },
    );
  });
}

async function main() {
  const admin = require('../functions/node_modules/firebase-admin');
  admin.initializeApp({credential: initCredential(), projectId: 'erode-super-app'});
  const db = admin.firestore();
  const col = db.collection(COLLECTION);

  if (process.argv.includes('--check')) {
    const snap = await col.limit(5).get();
    console.log(`[relay] ${COLLECTION} readable; sampled ${snap.size} task(s).`);
    process.exit(0);
  }

  const inFlight = new Set();
  const deps = {
    createBridgeTask: defaultCreateBridgeTask,
    createGithubIssue: defaultCreateGithubIssue,
  };

  console.log(`[relay] Watching ${COLLECTION} with live handleRelayDocument executor...`);
  col.onSnapshot((snapshot) => {
    for (const change of snapshot.docChanges()) {
      if (change.type === 'removed') continue;
      const doc = change.doc;
      const data = doc.data() || {};
      const next = nextActionForTask(data);
      if (!next) continue;
      if (inFlight.has(doc.id)) continue;
      inFlight.add(doc.id);
      handleRelayDocument(db, doc, deps)
        .then((res) => {
          if (res?.to) {
            console.log(`[relay] ${doc.id}: ${res.from} -> ${res.to}`);
          } else if (res?.error) {
            console.error(`[relay] ${doc.id} error (retry ${res.retryCount}): ${res.error}`);
          }
        })
        .catch((err) => {
          console.error(`[relay] ${doc.id} unexpected error:`, err?.message || err);
        })
        .finally(() => {
          inFlight.delete(doc.id);
        });
    }
  }, (err) => {
    console.error('[relay] Snapshot error:', err.message || err);
  });
}

if (require.main === module) {
  main().catch((err) => {
    console.error('[relay] Fatal:', err.message || err);
    process.exit(1);
  });
}

module.exports = {
  COLLECTION,
  ALLOWED_TRANSITIONS,
  canTransition,
  buildTransitionUpdate,
  nextActionForTask,
  handleRelayDocument,
};
