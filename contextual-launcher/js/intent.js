.pragma library

// Contextual Launcher — intent search (Omarchy port).
//
// Mirrors noctalia/lib/intent.luau. PRODUCT.md § "Search understands intent,
// not only titles": a phrase such as "prepare this file for review" may select
// a workflow. It stays predictable - a weak match only shows candidates and
// nothing ever runs by itself.
//
// Pure data + string work. The overlay uses it to boost candidates; only the
// service can execute anything.

// An intent needs *every* one of its tokens; order does not matter, so
// "review my changes" and "changes review" both resolve. Tokens are matched
// against the query, never against the candidate list.
var INTENTS = [
    { tokens: ["prepare", "review"], target: "workflow.review-changes" },
    { tokens: ["prepare", "changes"], target: "workflow.review-changes" },
    { tokens: ["review", "changes"], target: "workflow.review-changes" },
    { tokens: ["review", "diff"], target: "workflow.review-changes" },
    { tokens: ["what", "changed"], target: "workflow.review-changes" },
    { tokens: ["check", "changes"], target: "workflow.review-changes" },
    { tokens: ["save", "review"], target: "workflow.capture-review" },
    { tokens: ["capture", "review"], target: "workflow.capture-review" },
    { tokens: ["save", "changes"], target: "workflow.capture-review" },
    { tokens: ["open", "github"], target: "git.open-remote" },
    { tokens: ["open", "terminal"], target: "terminal.open-project" },
    { tokens: ["copy", "path"], target: "file.copy-path" },
    { tokens: ["git", "status"], target: "git.status" },
];

// Stronger than fuzzy noise, weaker than an exact alias match (4000), so the
// user's own words always win over a guessed intent.
var BOOST = 2500;

function tokens(query) {
    var out = [];
    var words = String(query === null || query === undefined ? "" : query).toLowerCase().match(/[a-z0-9]+/g);
    if (!words) return out;
    for (var i = 0; i < words.length; i++) out.push(words[i]);
    return out;
}

function _contains(list, value) {
    for (var i = 0; i < list.length; i++) {
        if (list[i] === value) return true;
    }
    return false;
}

// Returns { actionId, matched } when exactly one target matches, or null when
// nothing matches (weak query) or when two intents disagree (ambiguous - show
// candidates, boost nothing).
function resolve(query) {
    var words = tokens(query);
    if (words.length < 2) return null;

    var found = [];
    for (var i = 0; i < INTENTS.length; i++) {
        var intent = INTENTS[i];
        var matched = true;
        for (var j = 0; j < intent.tokens.length; j++) {
            if (!_contains(words, intent.tokens[j])) {
                matched = false;
                break;
            }
        }
        if (matched) found.push(intent);
    }
    if (found.length === 0) return null;

    var target = found[0].target;
    for (var k = 0; k < found.length; k++) {
        if (found[k].target !== target) return null;
    }
    return { actionId: target, matched: found.length };
}

// Boost map { actionId: boost } for a candidate list. The target is boosted
// only when it is actually a candidate for this snapshot, so an intent can
// never resurrect an unavailable action.
function boostFor(query, cands) {
    var resolved = resolve(query);
    if (!resolved) return null;
    for (var i = 0; i < (cands || []).length; i++) {
        if (cands[i].actionId === resolved.actionId) {
            var out = {};
            out[resolved.actionId] = BOOST;
            return out;
        }
    }
    return null;
}