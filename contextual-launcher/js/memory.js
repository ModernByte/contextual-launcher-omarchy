.pragma library

// Contextual Launcher — personal Action Memory (Omarchy port).
//
// Mirrors noctalia/lib/memory.luau. PRODUCT.md §8: an action repeated in the
// same application or project rises inside the dynamic list. Memory is on
// device, per app and per project (never a global smear), cannot move pinned
// shortcuts and is resettable in one action.
//
// Pure data: the service owns loading, recording and persistence. Only action
// ids and scope keys are stored - no payload, no clipboard, no selection.

.import "context.js" as Context

var VERSION = 1;

// Bounds keep the stored file small and the ranking predictable.
var MAX_SCOPES = 40;      // app/project scopes kept in total
var MAX_ACTIONS = 12;     // distinct actions remembered per scope
var PER_SCOPE_CAP = 4;    // bonus contributed by one scope
var MAX_BONUS = 8;        // bonus ceiling, far below a pinned slot (+1000)

function _fieldValue(fields, name) {
    var field = fields && fields[name];
    if (!Context.available(field)) return null;
    var value = String(field.value);
    return value === "" ? null : value;
}

// Memory is scoped: an action learned in the editor does not leak into a
// browser.
function scopeKeys(snap) {
    var fields = (snap && snap.fields) || {};
    var keys = [];
    var app = _fieldValue(fields, "application");
    if (app) keys.push("app:" + app);
    var project = _fieldValue(fields, "project");
    if (project) keys.push("project:" + project);
    return keys;
}

function empty() {
    return { version: VERSION, scopes: {} };
}

function _trimScope(scope, limit) {
    var list = [];
    for (var id in scope) {
        if (!scope.hasOwnProperty(id)) continue;
        var entry = scope[id];
        if (!entry || typeof entry !== "object") continue;
        var n = Number(entry.n) || 0;
        if (n <= 0) continue;
        list.push({ id: id, n: n, at: Number(entry.at) || 0 });
    }
    list.sort(function (a, b) {
        if (a.at !== b.at) return b.at - a.at;
        return b.n - a.n;
    });
    var out = {};
    for (var i = 0; i < list.length && i < limit; i++) {
        out[list[i].id] = { n: list[i].n, at: list[i].at };
    }
    return out;
}

// Defensive load: a hand-edited or older file never crashes the service.
function sanitize(raw) {
    var out = empty();
    if (!raw || typeof raw !== "object" || !raw.scopes || typeof raw.scopes !== "object") {
        return out;
    }
    for (var key in raw.scopes) {
        if (!raw.scopes.hasOwnProperty(key) || typeof key !== "string") continue;
        var scope = raw.scopes[key];
        if (!scope || typeof scope !== "object") continue;
        var trimmed = _trimScope(scope, MAX_ACTIONS);
        if (Object.keys(trimmed).length > 0) out.scopes[key] = trimmed;
    }
    return trim(out);
}

function trim(memory) {
    var out = empty();
    var scopes = (memory && memory.scopes) || {};
    var keys = [];
    for (var key in scopes) {
        if (!scopes.hasOwnProperty(key)) continue;
        var newest = 0;
        var scope = scopes[key] || {};
        for (var id in scope) {
            if (!scope.hasOwnProperty(id)) continue;
            var at = Number(scope[id].at) || 0;
            if (at > newest) newest = at;
        }
        keys.push({ key: key, at: newest });
    }
    keys.sort(function (a, b) { return b.at - a.at; });
    for (var i = 0; i < keys.length && i < MAX_SCOPES; i++) {
        out.scopes[keys[i].key] = scopes[keys[i].key];
    }
    return out;
}

function record(memory, snap, actionId, now) {
    var next = sanitize(memory);
    if (typeof actionId !== "string" || actionId === "") return next;
    var at = Number(now) || 0;

    var keys = scopeKeys(snap);
    for (var i = 0; i < keys.length; i++) {
        var key = keys[i];
        var scope = next.scopes[key] || {};
        var entry = scope[actionId] || { n: 0, at: at };
        entry.n = Math.min((Number(entry.n) || 0) + 1, 999);
        entry.at = at;
        scope[actionId] = entry;
        next.scopes[key] = _trimScope(scope, MAX_ACTIONS);
    }
    return trim(next);
}

function count(memory, snap, actionId) {
    var total = 0;
    var scopes = (memory && memory.scopes) || {};
    var keys = scopeKeys(snap);
    for (var i = 0; i < keys.length; i++) {
        var entry = scopes[keys[i]] && scopes[keys[i]][actionId];
        if (entry) total += Number(entry.n) || 0;
    }
    return total;
}

function bonus(memory, snap, actionId) {
    var total = 0;
    var scopes = (memory && memory.scopes) || {};
    var keys = scopeKeys(snap);
    for (var i = 0; i < keys.length; i++) {
        var entry = scopes[keys[i]] && scopes[keys[i]][actionId];
        if (entry) total += Math.min(Number(entry.n) || 0, PER_SCOPE_CAP);
    }
    return Math.min(total, MAX_BONUS);
}

function size(memory) {
    var scopes = (memory && memory.scopes) || {};
    return Object.keys(scopes).length;
}

// Maintenance commands are not "actions the user repeats" and are not worth
// remembering; recording them would only add noise.
function trackable(actionId) {
    if (typeof actionId !== "string") return false;
    if (/^context\./.test(actionId)) return false;
    if (/^memory\./.test(actionId)) return false;
    if (/^packs\./.test(actionId)) return false;
    return true;
}