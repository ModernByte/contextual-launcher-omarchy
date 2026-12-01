// Contextual Launcher — built-in workflows (Omarchy port).

var Workflow = {};

var RISK_RANK = { safe: 1, local: 2, modify: 3, external: 4, critical: 5 };

function maxRisk(steps) {
  var worst = "safe", rank = 1;
  for (var i = 0; i < steps.length; i++) {
    var r = RISK_RANK[steps[i].riskLevel] || 1;
    if (r > rank) { worst = steps[i].riskLevel; rank = r; }
  }
  return worst;
}

var coreDefs = [
  {
    id: "workflow.review-changes",
    label: "Review current changes",
    description: "git status, diff stat and diff for the project",
    icon: "git-branch", category: "workflow",
    aliases: ["review", "changes", "diff", "review changes"],
    requiredContext: ["project"], priority: 55,
    steps: [
      { id: "status", label: "git status", riskLevel: "local", kind: "git-status" },
      { id: "stat", label: "diff stat", riskLevel: "local", kind: "git-diff-stat" },
      { id: "diff", label: "git diff", riskLevel: "local", kind: "git-diff" },
    ],
  },
  {
    id: "workflow.capture-review",
    label: "Capture review",
    description: "git status, then capture the situation to the Inbox",
    icon: "inbox", category: "workflow",
    aliases: ["capture review", "save review", "review inbox"],
    requiredContext: ["project"], priority: 45,
    steps: [
      { id: "status", label: "git status", riskLevel: "local", kind: "git-status" },
      { id: "capture", label: "capture to Inbox", riskLevel: "modify", kind: "inbox-capture" },
    ],
  },
];

for (var i = 0; i < coreDefs.length; i++) {
  coreDefs[i].riskLevel = maxRisk(coreDefs[i].steps);
  coreDefs[i].stepCount = coreDefs[i].steps.length;
}

Workflow.defs = coreDefs.slice();
Workflow.byId = {};
for (var i = 0; i < coreDefs.length; i++) Workflow.byId[coreDefs[i].id] = coreDefs[i];

Workflow.registerPacks = function (packWorkflows) {
  var all = coreDefs.slice();
  var byId = {};
  for (var i = 0; i < coreDefs.length; i++) byId[coreDefs[i].id] = coreDefs[i];
  var added = 0;
  for (var i = 0; i < (packWorkflows || []).length; i++) {
    var def = packWorkflows[i];
    if (byId[def.id] === undefined) { all.push(def); byId[def.id] = def; added++; }
  }
  Workflow.defs = all;
  Workflow.byId = byId;
  return added;
};

Workflow.get = function (id) { return Workflow.byId[id]; };

Workflow.newRun = function (def, snapshotId, runId) {
  var steps = [];
  for (var i = 0; i < def.steps.length; i++) {
    var step = def.steps[i];
    steps.push({
      id: step.id, label: step.label, kind: step.kind,
      riskLevel: step.riskLevel, command: step.command,
      status: "pending", lines: [],
    });
  }
  return {
    runId: runId, workflowId: def.id, title: def.label,
    snapshotId: snapshotId, stepIndex: 0, steps: steps,
  };
};

Workflow.current = function (run) {
  if (!run) return null;
  return run.steps[run.stepIndex];
};

Workflow.isRiskGated = function (step) {
  if (!step) return false;
  return step.riskLevel === "modify" || step.riskLevel === "external" || step.riskLevel === "critical";
};

return Workflow;
