.pragma library

// Contextual Launcher — Command Mode search (Omarchy port).
//
// Mirrors noctalia/lib/search.luau. Deterministic alias + fuzzy matching; no
// model, no network. Pinned actions stay first, results otherwise rank by
// match, then by the snapshot score.

// Deterministic subsequence matcher: every query character must appear in
// order; consecutive hits score more. Returns a number or null.
function fuzzyScore(query, text) {
    var q = String(query || "").toLowerCase();
    var t = String(text || "").toLowerCase();
    if (q === "") return 0;
    var qi = 0;
    var score = 0;
    var streak = 0;
    for (var i = 0; i < t.length; i++) {
        if (t.charAt(i) === q.charAt(qi)) {
            qi++;
            streak++;
            score += streak;
            if (qi >= q.length) return score;
        } else {
            streak = 0;
        }
    }
    return null;
}

// `intent` is an optional { actionId: boost } map from intent.js. It only
// reorders: it never filters and never executes.
function filter(cands, query, intent) {
    var q = String(query === null || query === undefined ? "" : query).toLowerCase();
    if (q === "") return (cands || []).slice();

    var out = [];
    for (var i = 0; i < (cands || []).length; i++) {
        var c = cands[i];
        var best = null;
        var label = String(c.label || "").toLowerCase();

        if (label.indexOf(q) === 0) best = 3000;
        var fuzzy = fuzzyScore(q, label);
        if (fuzzy !== null && (best === null || fuzzy > best)) best = fuzzy;

        var aliases = c.aliases || [];
        for (var a = 0; a < aliases.length; a++) {
            var alias = String(aliases[a]).toLowerCase();
            if (alias === q) {
                best = Math.max(best === null ? 0 : best, 4000);
            } else if (alias.indexOf(q) !== -1) {
                best = Math.max(best === null ? 0 : best, 1500);
            }
            var aliasFuzzy = fuzzyScore(q, alias);
            if (aliasFuzzy !== null) {
                best = Math.max(best === null ? 0 : best, aliasFuzzy - 100);
            }
        }

        if (intent && intent[c.actionId]) {
            best = Math.max(best === null ? 0 : best, intent[c.actionId]);
        }

        if (best !== null) out.push({ c: c, m: best });
    }

    out.sort(function (x, y) {
        if (x.c.pinned !== y.c.pinned) return x.c.pinned ? -1 : 1;
        if (x.m !== y.m) return y.m - x.m;
        return (y.c.score || 0) - (x.c.score || 0);
    });

    var result = [];
    for (var k = 0; k < out.length; k++) result.push(out[k].c);
    return result;
}