.pragma library

// Contextual Launcher — bounded process pool (Omarchy / Quickshell port).
//
// The host adapter needs a small, fixed number of child processes: a git status
// must never queue behind a git push, and an extractor must never grow the
// process table. This module is the pure accounting half of that: a slot counter
// plus a FIFO queue, with no timers, no processes and no host access, so it is
// deterministic and testable headless.
//
// Time comes from the adapter, never from here: `expire()` is how the caller says
// "this request died of its own timeout". Everything this module knows is the
// state object it was given, which keeps the module free of globals and lets one
// engine host several pools.
//
// Ownership: docs/ARCHITECTURE.md (fake isolation = clear ownership),
// docs/INTEGRATION.md §2 (never block the shell's main thread).

var DEFAULT_LIMIT = 4;

// A pool request is `{ key, timeout }`. `key` is an opaque string the adapter
// uses to find a group of requests again (`cancelKey`); `timeout` is carried but
// never interpreted here.

function create(limit) {
    var cap = (limit === undefined || limit === null) ? DEFAULT_LIMIT : Number(limit);
    if (!isFinite(cap) || cap < 1) cap = DEFAULT_LIMIT;
    cap = Math.floor(cap);
    return {
        limit: cap,
        seq: 0,
        active: [],     // [{ id, key, request }]
        queue: [],      // [{ id, key, request }]
    };
}

function limitOf(state) {
    return state ? state.limit : 0;
}

// Starts the request now when a slot is free, otherwise puts it at the back of
// the queue. The id is returned either way so the caller can `finish`/`expire`
// it, and so a promoted request can be matched to its process.
function submit(state, request) {
    if (!state) return { id: null, start: false };

    var req = request || {};
    var key = (req.key === undefined || req.key === null) ? "" : String(req.key);

    state.seq += 1;
    var entry = { id: "p" + String(state.seq), key: key, request: req };

    if (state.active.length < state.limit) {
        state.active.push(entry);
        return { id: entry.id, start: true };
    }

    state.queue.push(entry);
    return { id: entry.id, start: false };
}

// The request finished (successfully or not): free its slot and hand over the
// next queued request, if any. Returns `{ start: request | null, id }`, where
// `id` is the promoted request's id (null when the queue is empty), so the
// adapter can look up the process it now has to start.
function finish(state, id) {
    return _release(state, id);
}

// Same release, but the caller says the request ran out of its timeout. The
// adapter answers with (-1, "", "timed out") and kills the child; the pool only
// cares that the slot is free again.
function expire(state, id) {
    return _release(state, id);
}

// Drops every request with this key, active and queued. Used when a whole group
// became irrelevant (a superseded enrichment): a stale request must not hold a
// slot, and must not sit in the queue in front of the fresh one.
//
// Returns `{ cancelled, started }`:
//   cancelled: [{ id, request, active }] - the caller must answer/finish these;
//   started:   [{ id, request }]         - requests the pool promoted into the
//                                          slots the cancellation freed.
function cancelKey(state, key) {
    var out = { cancelled: [], started: [] };
    if (!state) return out;

    var wanted = String(key);

    for (var i = state.active.length - 1; i >= 0; i--) {
        if (state.active[i].key !== wanted) continue;
        out.cancelled.push({
            id: state.active[i].id,
            request: state.active[i].request,
            active: true,
        });
        state.active.splice(i, 1);
    }

    for (var j = state.queue.length - 1; j >= 0; j--) {
        if (state.queue[j].key !== wanted) continue;
        out.cancelled.push({
            id: state.queue[j].id,
            request: state.queue[j].request,
            active: false,
        });
        state.queue.splice(j, 1);
    }

    // Cancelling active work frees slots; the queue must not stall behind them.
    while (state.active.length < state.limit && state.queue.length > 0) {
        var next = state.queue.shift();
        state.active.push(next);
        out.started.push({ id: next.id, request: next.request });
    }

    return out;
}

// Ids only: enough for tests and the debug panel, and impossible to mutate by
// accident from the outside.
function active(state) {
    var out = [];
    if (!state) return out;
    for (var i = 0; i < state.active.length; i++) out.push(state.active[i].id);
    return out;
}

function pending(state) {
    var out = [];
    if (!state) return out;
    for (var i = 0; i < state.queue.length; i++) out.push(state.queue[i].id);
    return out;
}

// ---- internals -------------------------------------------------------------

function _release(state, id) {
    if (!state || id === null || id === undefined) return { start: null, id: null };

    var index = _indexOf(state.active, id);
    if (index !== -1) {
        state.active.splice(index, 1);
        return _promote(state);
    }

    // A queued request cannot finish: it never held a slot. It is still dropped
    // so a stale id cannot sit in the queue forever.
    var queued = _indexOf(state.queue, id);
    if (queued !== -1) state.queue.splice(queued, 1);
    return { start: null, id: null };
}

function _promote(state) {
    if (state.queue.length === 0) return { start: null, id: null };
    var next = state.queue.shift();
    state.active.push(next);
    return { start: next.request, id: next.id };
}

function _indexOf(list, id) {
    for (var i = 0; i < list.length; i++) {
        if (list[i].id === id) return i;
    }
    return -1;
}