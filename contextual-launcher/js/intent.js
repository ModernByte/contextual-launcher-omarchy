// Contextual Launcher — Intent search (Omarchy port).

var Intent = {};

Intent.PHRASE_WEIGHT = 2500;

Intent.match = function (phrase, candidate) {
  if (!phrase || !candidate) return 0;
  var q = String(phrase).toLowerCase().trim();
  if (q === "") return 0;
  var tokens = q.split(/\s+/);
  var text = (candidate.label || "") + " " + (candidate.actionId || "") + " " +
             ((candidate.aliases || []).join(" ")) + " " + (candidate.matchReason || "");
  text = text.toLowerCase();
  // word order free: every token must appear
  for (var i = 0; i < tokens.length; i++) {
    if (text.indexOf(tokens[i]) === -1) return 0;
  }
  // ambiguous single token that matches many -> no boost
  if (tokens.length === 1 && tokens[0].length < 3) return 0;
  return Intent.PHRASE_WEIGHT;
};

Intent.apply = function (candidates, phrase) {
  if (!phrase) return candidates.slice();
  var out = [];
  for (var i = 0; i < candidates.length; i++) {
    var c = candidates[i];
    var boost = Intent.match(phrase, c);
    out.push({ c: c, m: (c.score || 0) + boost });
  }
  out.sort(function (a, b) { return b.m - a.m; });
  var result = [];
  for (var i = 0; i < out.length; i++) result.push(out[i].c);
  return result;
};

return Intent;
