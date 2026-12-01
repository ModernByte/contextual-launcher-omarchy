.pragma library

// Contextual Launcher — persistence codec (Omarchy port).
//
// Mirrors the pure half of noctalia/lib/store.luau. Reading and writing files is
// the host's job: service.qml owns Quickshell FileView instances with
// `atomicWrites` enabled, and this module only provides the defensive codec
// and the size limits, so no host filesystem is touched here.
//
// Everything is corruption-safe: a truncated or hand-edited file degrades to
// the fallback value instead of breaking the service.

.import "memory.js" as Memory
.import "inbox.js" as Inbox
.import "history.js" as History

var PINS_MAX_SLOT = 5;
var HISTORY_LIMIT = 20;
var INBOX_LIMIT = 50;

function parse(raw, fallback) {
    if (raw === null || raw === undefined || raw === "") return fallback;
    try {
        var value = JSON.parse(String(raw));
        return (value === null || value === undefined) ? fallback : value;
    } catch (e) {
        return fallback;
    }
}

function stringify(value) {
    try {
        return JSON.stringify(value);
    } catch (e) {
        return null;
    }
}

// Pins address action definitions by id, so a slot map is small and stable;
// out-of-range or duplicate slots are dropped rather than trusted.
function sanitizePins(raw) {
    var out = {};
    if (!raw || typeof raw !== "object") return out;
    var used = {};
    for (var id in raw) {
        if (!raw.hasOwnProperty(id) || typeof id !== "string") continue;
        var slot = Number(raw[id]);
        if (!isFinite(slot) || slot < 1 || slot > PINS_MAX_SLOT) continue;
        slot = Math.floor(slot);
        if (used[slot]) continue;
        used[slot] = true;
        out[id] = slot;
    }
    return out;
}

// A locked snapshot is a preference: only a well-formed record is restored,
// and the transient fields are never trusted from disk.
function sanitizeLocked(raw) {
    if (!raw || typeof raw !== "object" || !raw.snapshot) return null;
    var snapshot = raw.snapshot;
    if (!snapshot.id || !snapshot.fields) return null;
    snapshot.locked = true;
    snapshot.fields.clipboardText = {
        value: null, source: "user", confidenceState: "unavailable",
        reason: "not stored",
    };
    snapshot.fields.selection = {
        value: null, source: "user", confidenceState: "unavailable",
        reason: "not stored",
    };
    return {
        snapshot: snapshot,
        lockedAt: Number(raw.lockedAt) || 0,
        valid: raw.valid !== false,
        invalidReason: raw.invalidReason || null,
    };
}

function sanitizeHistory(raw, limit) {
    if (!Array.isArray(raw)) return [];
    var cap = Math.max(1, Math.floor(limit || HISTORY_LIMIT));
    var out = [];
    for (var i = 0; i < raw.length && out.length < cap; i++) {
        var entry = raw[i];
        if (!entry || typeof entry !== "object" || !entry.id || !entry.snapshot) continue;
        entry.snapshot.locked = true;
        if (entry.snapshot.fields) {
            entry.snapshot.fields.clipboardText = {
                value: null, source: "user", confidenceState: "unavailable",
                reason: "not stored in history",
            };
            entry.snapshot.fields.selection = {
                value: null, source: "user", confidenceState: "unavailable",
                reason: "not stored in history",
            };
        }
        out.push(entry);
    }
    return out;
}

function sanitizeInbox(raw, limit) {
    return Inbox.sanitize(raw, limit || INBOX_LIMIT);
}

function sanitizeMemory(raw) {
    return Memory.sanitize(raw);
}

// One entry point so the service never stores an unsanitized payload.
function sanitizeKey(key, raw, limit) {
    if (key === "pins") return sanitizePins(raw);
    if (key === "locked") return sanitizeLocked(raw);
    if (key === "history") return sanitizeHistory(raw, limit);
    if (key === "inbox") return sanitizeInbox(raw, limit);
    if (key === "memory") return sanitizeMemory(raw);
    return raw;
}

function label(record) {
    return History.label(record);
}