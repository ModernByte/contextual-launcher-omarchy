.pragma library

// Contextual Launcher — ranking and Quick selection (Omarchy port).
//
// Mirrors noctalia/lib/score.luau. Ranking only: execution lives in service.qml.
// Normative: docs/PRODUCT.md §4, docs/UX-SPEC.md (Quick ≤ 5, pinned stability).

.import "context.js" as Context
.import "actions.js" as Actions
.import "workflow.js" as Workflow
.import "memory.js" as Memory

var CONF_RANK = { verified: 3, inferred: 2, unavailable: 1 };

var PIN_BONUS = 1000;   // a pinned slot outranks any organic score
var APP_BONUS = 25;     // the focused app family matches the action
var INFERRED_PENALTY = 10;

function _appMatches(def, derived) {
    if (def.app === "editor") return !!derived.isEditor;
    if (def.app === "terminal") return !!derived.isTerminal;
    if (def.app === "browser") return !!derived.isBrowser;
    return false;
}

function _hasRequired(snap, required) {
    for (var i = 0; i < (required || []).length; i++) {
        if (!Context.available(snap.fields[required[i]])) return false;
    }
    return true;
}

// Candidates are actions plus workflows, ranked for this frozen snapshot.
// `memory` is optional Action Memory; it is a nudge, never a shortcut.
function candidates(snap, pins, memory) {
    pins = pins || {};
    var out = [];

    var actions = Actions.defs();
    for (var i = 0; i < actions.length; i++) {
        var def = actions[i];
        if (!_hasRequired(snap, def.requiredContext)) continue;

        var confidence = Context.weakest(snap.fields, def.requiredContext);
        var score = def.priority || 50;
        if (_appMatches(def, snap.derived)) score += APP_BONUS;
        if (confidence === "inferred") score -= INFERRED_PENALTY;

        var bonus = Memory.bonus(memory, snap, def.id);
        if (bonus > 0) score += bonus;

        var slot = pins[def.id];
        if (slot) score += PIN_BONUS;

        out.push({
            actionId: def.id,
            label: def.label,
            description: def.description,
            icon: def.icon,
            category: def.category,
            aliases: def.aliases,
            riskLevel: def.riskLevel,
            score: score,
            contextConfidence: confidence,
            matchReason: bonus > 0
                ? Actions.reason(def, snap) + " · used often here"
                : Actions.reason(def, snap),
            pinned: slot !== null && slot !== undefined,
            stableShortcut: slot ? ("Ctrl+" + String(slot)) : null,
            remembered: bonus > 0,
            kind: "action",
            stepCount: 0,
        });
    }

    // Workflows are candidates too, but the row advertises the step count
    // instead of pretending to be a single action (UX-SPEC "Command Mode").
    var workflows = Workflow.defs();
    for (var j = 0; j < workflows.length; j++) {
        var wf = workflows[j];
        if (!_hasRequired(snap, wf.requiredContext)) continue;

        var wfConfidence = Context.weakest(snap.fields, wf.requiredContext);
        var wfScore = wf.priority || 50;
        if (wfConfidence === "inferred") wfScore -= INFERRED_PENALTY;

        out.push({
            actionId: wf.id,
            label: wf.label,
            description: wf.description,
            icon: wf.icon,
            category: "workflow",
            aliases: wf.aliases,
            riskLevel: wf.riskLevel,
            score: wfScore,
            contextConfidence: wfConfidence,
            matchReason: "Workflow · " + String(wf.steps.length) + " steps",
            pinned: false,
            stableShortcut: null,
            remembered: false,
            kind: "workflow",
            stepCount: wf.steps.length,
        });
    }

    out.sort(function (a, b) {
        if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
        if (a.pinned && b.pinned && a.stableShortcut !== b.stableShortcut) {
            return a.stableShortcut < b.stableShortcut ? -1 : 1;
        }
        if (a.score !== b.score) return b.score - a.score;
        return (CONF_RANK[b.contextConfidence] || 0) - (CONF_RANK[a.contextConfidence] || 0);
    });

    return out;
}

// Quick Mode is ≤ limit actions: no workflows, no maintenance commands, and no
// candidates whose whole context is unavailable (invariant 10 keeps those in
// Command Mode instead of dropping them entirely).
function quick(cands, limit) {
    var out = [];
    var cap = limit || 5;
    for (var i = 0; i < cands.length; i++) {
        if (out.length >= cap) break;
        var c = cands[i];
        if (c.contextConfidence === "unavailable") continue;
        if (c.kind === "workflow") continue;
        if (c.category === "memory" || c.category === "packs") continue;
        out.push(c);
    }
    return out;
}

// Universal commands survive an empty context: the overlay never shows a dead
// list just because extraction failed.
function universal(cands) {
    var out = [];
    for (var i = 0; i < cands.length; i++) {
        var def = Actions.get(cands[i].actionId);
        if (def && (def.requiredContext || []).length === 0) out.push(cands[i]);
    }
    return out;
}