.pragma library

// Contextual Launcher — built-in workflows (Omarchy port).
//
// Mirrors noctalia/lib/workflow.luau. A workflow is a user-visible sequence,
// not a hidden macro (PRODUCT.md §5): definitions are data, the service owns
// progress, cancellation and retry, the UI only renders the step timeline.
//
// Stages that would need an AI agent are deliberately absent: these built-ins
// use only local git and Inbox capture.

var RISK_RANK = { safe: 1, local: 2, modify: 3, external: 4, critical: 5 };

function maxRisk(steps) {
    var worst = "safe";
    var rank = 1;
    for (var i = 0; i < (steps || []).length; i++) {
        var current = RISK_RANK[steps[i].riskLevel] || 1;
        if (current > rank) {
            worst = steps[i].riskLevel;
            rank = current;
        }
    }
    return worst;
}

var CORE_DEFS = [
    {
        id: "workflow.review-changes",
        label: "Review current changes",
        description: "git status, diff stat and diff for the project",
        icon: "git-branch",
        category: "workflow",
        aliases: ["review", "changes", "diff", "review changes"],
        requiredContext: ["project"],
        priority: 55,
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
        icon: "inbox",
        category: "workflow",
        aliases: ["capture review", "save review", "review inbox"],
        requiredContext: ["project"],
        priority: 45,
        steps: [
            { id: "status", label: "git status", riskLevel: "local", kind: "git-status" },
            { id: "capture", label: "capture to Inbox", riskLevel: "modify", kind: "inbox-capture" },
        ],
    },
];

var _packDefs = [];

// The workflow never declares its own risk: it is the maximum of its steps, so
// a pack cannot hide a `modify` step behind a `safe` label.
function _withRisk(def) {
    def.riskLevel = maxRisk(def.steps);
    def.stepCount = def.steps.length;
    return def;
}

function defs() {
    var all = [];
    for (var i = 0; i < CORE_DEFS.length; i++) all.push(_withRisk(CORE_DEFS[i]));
    for (var j = 0; j < _packDefs.length; j++) all.push(_withRisk(_packDefs[j]));
    return all;
}

// Pack workflows arrive already validated and risk-computed; registration never
// replaces a core workflow.
function registerPacks(packWorkflows) {
    var known = {};
    for (var i = 0; i < CORE_DEFS.length; i++) known[CORE_DEFS[i].id] = true;
    var added = [];
    for (var j = 0; j < (packWorkflows || []).length; j++) {
        var def = packWorkflows[j];
        if (def && !known[def.id]) {
            known[def.id] = true;
            added.push(def);
        }
    }
    _packDefs = added;
    return added.length;
}

function get(id) {
    var all = defs();
    for (var i = 0; i < all.length; i++) {
        if (all[i].id === id) return all[i];
    }
    return null;
}

function newRun(def, snapshotId, runId) {
    var steps = [];
    for (var i = 0; i < def.steps.length; i++) {
        var step = def.steps[i];
        steps.push({
            id: step.id,
            label: step.label,
            kind: step.kind,
            riskLevel: step.riskLevel,
            command: step.command || null,
            status: "pending",
            lines: [],
        });
    }
    return {
        runId: runId,
        workflowId: def.id,
        title: def.label,
        snapshotId: snapshotId,
        stepIndex: 0,
        steps: steps,
    };
}

function current(run) {
    if (!run || !run.steps) return null;
    return run.steps[run.stepIndex] || null;
}

function isRiskGated(step) {
    if (!step) return false;
    return step.riskLevel === "modify"
        || step.riskLevel === "external"
        || step.riskLevel === "critical";
}