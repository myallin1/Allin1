const test = require('node:test');
const assert = require('node:assert/strict');
const {
  canTransition,
  buildTransitionUpdate,
  nextActionForTask,
  handleRelayDocument,
} = require('./chitti_team_relay');

test('happy-path full team relay transitions are valid', () => {
  assert.equal(canTransition('queued', 'cto_plan_ready'), true);
  assert.equal(canTransition('cto_plan_ready', 'approved'), true);
  assert.equal(canTransition('approved', 'codex_working'), true);
  assert.equal(canTransition('codex_working', 'needs_audit'), true);
  assert.equal(canTransition('needs_audit', 'audit_done'), true);
});

test('cannot skip approval gate straight to codex_working', () => {
  assert.equal(canTransition('queued', 'codex_working'), false);
  assert.equal(canTransition('cto_plan_ready', 'codex_working'), false);
});

test('buildTransitionUpdate blocks codex_working without approvedBy', () => {
  assert.throws(
    () => buildTransitionUpdate({stage: 'approved'}, 'codex_working'),
    /approvedBy/,
  );
});

test('buildTransitionUpdate records history and metadata cleanly', () => {
  const updated = buildTransitionUpdate(
    {stage: 'approved', approvedBy: 'myallin1', history: []},
    'codex_working',
    {by: 'codex_issue_worker', note: 'started worktree', at: '2026-12-20T08:00:00Z'},
  );
  assert.equal(updated.stage, 'codex_working');
  assert.equal(updated.history.length, 1);
  assert.equal(updated.history[0].from, 'approved');
  assert.equal(updated.history[0].to, 'codex_working');
});

test('needs_audit may reopen codex_working on rework', () => {
  assert.equal(canTransition('needs_audit', 'codex_working'), true);
  assert.equal(canTransition('audit_done', 'queued'), false);
});

test('nextActionForTask routes each stage to the right actor', () => {
  assert.equal(nextActionForTask({stage: 'queued'}).actor, 'antigravity_cto');
  assert.equal(nextActionForTask({stage: 'cto_plan_ready'}).actor, 'admin_owner');
  assert.equal(nextActionForTask({stage: 'approved'}).actor, 'codex_coder');
  assert.equal(nextActionForTask({stage: 'needs_audit'}).actor, 'antigravity_cto');
  assert.equal(nextActionForTask({stage: 'audit_done'}), null);
});

function makeDoc(id, initial) {
  let state = {...initial};
  return {
    id,
    data: () => state,
    ref: {
      set: async (patch) => {
        state = {...state, ...patch};
      },
    },
    getState: () => state,
  };
}

test('handleRelayDocument executes queued -> cto_plan_ready with bridgeTaskId', async () => {
  const doc = makeDoc('t1', {stage: 'queued', prompt: 'Add update badge'});
  const res = await handleRelayDocument({}, doc, {
    createBridgeTask: async () => 'bridge_123',
  });
  assert.equal(res.to, 'cto_plan_ready');
  assert.equal(doc.getState().bridgeTaskId, 'bridge_123');
});

test('handleRelayDocument executes approved -> codex_working creating [chitti-codex] issue', async () => {
  const doc = makeDoc('t2', {stage: 'approved', approvedBy: 'myallin1', title: 'Fix relay'});
  const res = await handleRelayDocument({}, doc, {
    createGithubIssue: async () => ({number: 310, url: 'https://github.com/myallin1/Allin1/issues/310'}),
  });
  assert.equal(res.to, 'codex_working');
  assert.equal(doc.getState().issueNumber, 310);
});

test('handleRelayDocument advances codex_working -> needs_audit -> audit_done', async () => {
  const doc = makeDoc('t3', {stage: 'codex_working', prUrl: 'https://github.com/myallin1/Allin1/pull/311'});
  const r1 = await handleRelayDocument({}, doc);
  assert.equal(r1.to, 'needs_audit');
  doc.getState().auditVerdict = 'PASS';
  const r2 = await handleRelayDocument({}, doc);
  assert.equal(r2.to, 'audit_done');
  assert.match(doc.getState().auditSummary, /PASS/);
});
