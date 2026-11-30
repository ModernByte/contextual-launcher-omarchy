// Contextual Launcher — alias + fuzzy search (Omarchy port).
//
// Mirrors noctalia/lib/search.luau. Pure string work; no side effects.
// MVP is deterministic: aliases, keywords, fuzzy match. No model required.

var Search = {};

Search.filter = function (cands, query) {
  query = (query || ""):toString ? (query || "").toString() : "";
  query = query.toLowerCase();
  if (query === "") return cands.slice();

  var out = [];
  for (var i = 0; i < cands.length; i++) {
    var c = cands[i];
    var best = null;
    var labels = [c.label, c.actionId];
    if (c.aliases) {
      for (var a = 0; a < c.aliases.length; a++) labels.push(c.aliases[a]);
    }
    if (c.matchReason) labels.push(c.matchReason);
    for (var l = 0; l < labels.length; l++) {
      var s = (labels[l] || "").toString().toLowerCase();
      // Exact alias/keyword match is strongest.
      if (s.indexOf(query) !== -1) {
        var score = s === query ? 5000 : (s.indexOf(query) === 0 ? 4500 : 4000);
        best = Math.max(best || 0, score);
        continue;
      }
      // Fuzzy: every query char must appear in order.
      var fi = 0, matched = 0;
      for (var k = 0; k < s.length; k++) {
        if (s.charAt(k) === query.charAt(fi)) { matched++; fi++; }
        if (fi === query.length) break;
      }
      if (fi === query.length) {
        var fuzzy = 3000 - matched * 2;
        best = Math.max(best || 0, fuzzy);
      }
    }
    if (best !== null) {
      out.push({ c: c, m: best });
    }
  }
  out.sort(function (a, b) { return b.m - a.m; });
  var result = [];
  for (var i = 0; i < out.length; i++) result.push(out[i].c);
  return result;
};

return Search;