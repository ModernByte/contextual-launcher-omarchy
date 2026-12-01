.pragma library

// Contextual Launcher — situation history and Context Diff (Omarchy port).
//
// Mirrors noctalia/lib/history.luau. A "situation" is a compact record of a
// snapshot, not a command log (docs/PRODUCT.md §6). History is a local ring
// buffer; Context Diff compares the current snapshot with the previous
// situation of the same project/file/url group (docs/UX-SPEC.md "Context Mode").
//
// Pure helpers only: persistence and the host stay in the service.

.import "context.js" as Context

// The fields that define a situation. `title` and `workspace` change too often
// to be part of the identity key.
var TRACKED = ["project", "file", "url", "application"];

function _value(field) {
    return Context.available(field) ? String(field.value) : null;
}

// A full snapshot kept for Timeline jump-back. Clipboard text and selection are
// erased: they are transient, may hold secrets, and the spec never persists
// them.
function snapshotForRestore(snap) {
    var copy = Context.deepCopySnapshot(snap);
    copy.locked = true;
    copy.fields.clipboardText = Context.unavailable("not stored in history", "user");
    copy.fields.selection = Context.unavailable("not stored in history", "user");
    return copy;
}

function record(snap) {
    var fields = snap.fields || {};
    var item = {
        id: snap.id,
        takenAt: snap.takenAt,
        application: _value(fields.application),
        project: _value(fields.project),
        file: _value(fields.file),
        url: _value(fields.url),
        workspace: _value(fields.workspace),
        snapshot: snapshotForRestore(snap),
    };
    item.key = item.project || item.file || item.url || "global";
    return item;
}

function find(list, id) {
    for (var i = 0; i < (list || []).length; i++) {
        if (list[i].id === id) return list[i];
    }
    return null;
}

function key(item) {
    return (item && (item.key || item.project || item.file || item.url)) || "global";
}

function keyForSnapshot(snap) {
    var fields = (snap && snap.fields) || {};
    return _value(fields.project) || _value(fields.file) || _value(fields.url) || "global";
}

function same(a, b) {
    if (!a || !b) return false;
    for (var i = 0; i < TRACKED.length; i++) {
        if (a[TRACKED[i]] !== b[TRACKED[i]]) return false;
    }
    return true;
}

// Newest-first ring buffer. Re-summoning the same situation refreshes the head
// instead of pushing a duplicate, so history stays a list of situations rather
// than a scroll of every open.
function push(list, item, limit) {
    var cap = Math.max(1, Math.floor(limit || 20));
    var source = list || [];
    var out = [item];
    var start = (source.length > 0 && same(source[0], item)) ? 1 : 0;
    for (var i = start; i < source.length; i++) {
        if (out.length >= cap) break;
        out.push(source[i]);
    }
    return out;
}

function previous(list, item) {
    var wanted = key(item);
    for (var i = 0; i < (list || []).length; i++) {
        if (list[i].id !== item.id && key(list[i]) === wanted) return list[i];
    }
    return null;
}

function label(item) {
    if (!item) return null;
    var parts = [];
    if (item.project) parts.push(Context.basename(item.project));
    if (item.file) parts.push(Context.basename(item.file));
    if (item.url) parts.push(Context.domain(item.url));
    if (parts.length === 0) parts.push(item.application || "No project context");
    return parts.join(" / ");
}

function _short(name, value) {
    if (value === null || value === undefined) return "none";
    if (name === "project" || name === "file") return Context.basename(value);
    if (name === "url") return Context.domain(value);
    return value;
}

function diff(previousItem, current) {
    if (!previousItem || !current) return null;
    var changes = [];
    var names = ["project", "file", "url", "application", "workspace"];
    for (var i = 0; i < names.length; i++) {
        var name = names[i];
        if (previousItem[name] !== current[name]) {
            changes.push(name + ": " + _short(name, previousItem[name])
                + " → " + _short(name, current[name]));
        }
    }
    // The identity key is the same by construction; if nothing changed the
    // situations differ only in volatile data (title) and there is nothing to
    // show.
    if (changes.length === 0) return null;
    return {
        previous: label(previousItem),
        current: label(current),
        changes: changes,
    };
}