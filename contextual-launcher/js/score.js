// Contextual Launcher — action scoring and Quick selection (Omarchy port).
//
// Mirrors noctalia/lib/score.luau. Ranking only. Execution lives in service.qml.

var Score = {};

var CONF_RANK = { verified: 3, inferred: 2, unavailable: 1 };

var appMatches = function (def, derived) {
  if (def.app === "editor") return !!derived.isEditor;
  if (def.app === "terminal") return !!derived.isTerminal;
  if (def.app === "browser") return !!derived.isBrowser;
  return false;
};

Score.candidates = function (snap, pins) {
  var out = [];
  pins = pins || {};
  var defs = Actions.defs || [];
  for (var i = 0; i < defs.length; i++) {
    var def = defs[i];
    var required = def.requiredContext || [];
    var available = true;
    for (var r = 0; r < required.length; r++) {
      var f = snap.fields[required[r]];
      if (!Context.available(f)) { available = false; break; }
    }
    if (available) {
      var confidence = Context.weakest(snap.fields, required);
      var score = def.priority || 50;
      if (appMatches(def, snap.derived)) score += 25;
      if (confidence === "inferred") score -= 10;
      var slot = pins[def.id];
      if (slot) score += 1000;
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
        matchReason: Actions.reason(def, snap),
        pinned: slot !== null && slot !== undefined,
        stableShortcut: slot ? ("Ctrl+" + String(slot)) : null,
        kind: "action",
      });
    }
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
};

// Quick top-5: actions only, no workflows, no maintenance commands.
Score.quick = function (cands, limit) {
  var out = [];
  limit = limit || 5;
  for (var i = 0; i < cands.length; i++) {
    if (out.length >= limit) break;
    var c = cands[i];
    if (c.contextConfidence !== "unavailable"
        && c.kind === "action"
        && c.category !== "memory") {
      out.push(c);
    }
  }
  return out;
};

return Score;