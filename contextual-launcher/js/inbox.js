.pragma library

// Contextual Launcher — local Inbox capture (Omarchy port).
//
// Mirrors noctalia/lib/inbox.luau. Inbox is the "capture now, triage later"
// surface (docs/PRODUCT.md §7). An item records the declared snapshot fields
// only: application, project, file, URL, workspace and timestamp. `selection`
// is unavailable on this host and `clipboardText` is never persisted, so an
// inbox item cannot smuggle a secret out of the overlay.
//
// Pure helpers only: the service owns persistence.

.import "context.js" as Context

var MAX_ITEMS = 50;

var _seq = 0;

function _value(field) {
    return Context.available(field) ? String(field.value) : null;
}

function item(snap) {
    _seq++;
    var fields = snap.fields || {};
    var out = {
        id: "inbox-" + String(snap.takenAt) + "-" + String(_seq),
        takenAt: snap.takenAt,
        kind: "capture",
        application: _value(fields.application),
        project: _value(fields.project),
        file: _value(fields.file),
        url: _value(fields.url),
        workspace: _value(fields.workspace),
    };
    out.key = out.project || out.file || out.url || "global";
    return out;
}

function label(captured) {
    if (!captured) return "";
    var parts = [];
    if (captured.project) parts.push(Context.basename(captured.project));
    if (captured.file) parts.push(Context.basename(captured.file));
    if (captured.url) parts.push(Context.domain(captured.url));
    if (parts.length === 0) parts.push(captured.application || "No project context");
    return parts.join(" / ");
}

function push(list, captured, limit) {
    var cap = Math.max(1, Math.floor(limit || MAX_ITEMS));
    var out = [captured];
    var source = list || [];
    for (var i = 0; i < source.length; i++) {
        if (out.length >= cap) break;
        if (source[i] && source[i].id !== captured.id) out.push(source[i]);
    }
    return out;
}

function remove(list, id) {
    var out = [];
    var source = list || [];
    for (var i = 0; i < source.length; i++) {
        if (source[i] && source[i].id !== id) out.push(source[i]);
    }
    return out;
}

function find(list, id) {
    for (var i = 0; i < (list || []).length; i++) {
        if (list[i].id === id) return list[i];
    }
    return null;
}

// Defensive load: a hand-edited or truncated inbox never crashes the service.
function sanitize(raw, limit) {
    if (!Array.isArray(raw)) return [];
    var cap = Math.max(1, Math.floor(limit || MAX_ITEMS));
    var out = [];
    for (var i = 0; i < raw.length && out.length < cap; i++) {
        var entry = raw[i];
        if (entry && typeof entry === "object" && typeof entry.id === "string") out.push(entry);
    }
    return out;
}