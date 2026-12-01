// Contextual Launcher — Action Memory (Omarchy port).
// Mirrors noctalia/lib/memory.luau. Pure data; service owns persistence.

var Memory = {};

Memory.VERSION = 1;
Memory.MAX_SCOPES = 40;
Memory.MAX_ACTIONS = 12;
Memory.PER_SCOPE_CAP = 4;
Memory.MAX_BONUS = 8;

function fieldValue(fields, name) {
  var f = fields && fields[name];
  if (f && f.value !== null && f.value !== undefined && f.value !== "" &&
      f.confidenceState !== "unavailable") {
    return String(f.value);
  }
  return null;
}

Memory.scopeKeys = function (snap) {
  var fields = (snap && snap.fields) || {};
  var keys = [];
  var app = fieldValue(fields, "application");
  if (app) keys.push("app:" + app);
  var project = fieldValue(fields, "project");
  if (project) keys.push("project:" + project);
  return keys;
};

Memory.empty = function () { return { version: Memory.VERSION, scopes: {} }; };

function trimScope(scope, limit) {
  var list = [];
  for (var id in scope) {
    if (scope.hasOwnProperty(id)) {
      var e = scope[id];
      if (e && typeof e === "object") {
        var n = Number(e.n) || 0;
        var at = Number(e.at) || 0;
        if (n > 0) list.push({ id: id, n: n, at: at });
      }
    }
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

Memory.sanitize = function (raw) {
  var out = Memory.empty();
  if (!raw || typeof raw !== "object" || !raw.scopes || typeof raw.scopes !== "object") return out;
  for (var key in raw.scopes) {
    if (raw.scopes.hasOwnProperty(key) && typeof key === "string") {
      var trimmed = trimScope(raw.scopes[key], Memory.MAX_ACTIONS);
      if (Object.keys(trimmed).length > 0) out.scopes[key] = trimmed;
    }
  }
  return Memory.trim(out);
};

Memory.trim = function (memory) {
  var out = { version: Memory.VERSION, scopes: {} };
  var keys = [];
  var scopes = (memory && memory.scopes) || {};
  for (var key in scopes) {
    if (scopes.hasOwnProperty(key)) {
      var scope = scopes[key];
      var newest = 0;
      for (var id in scope) {
        if (scope.hasOwnProperty(id)) {
          var at = Number(scope[id].at) || 0;
          if (at > newest) newest = at;
        }
      }
      keys.push({ key: key, at: newest });
    }
  }
  keys.sort(function (a, b) { return b.at - a.at; });
  for (var i = 0; i < keys.length && i < Memory.MAX_SCOPES; i++) {
    out.scopes[keys[i].key] = scopes[keys[i].key];
  }
  return out;
};

Memory.record = function (memory, snap, actionId, now) {
  memory = Memory.sanitize(memory);
  if (typeof actionId !== "string" || actionId === "") return memory;
  var at = Number(now) || 0;
  var keys = Memory.scopeKeys(snap);
  for (var k = 0; k < keys.length; k++) {
    var key = keys[k];
    var scope = memory.scopes[key] || {};
    var entry = scope[actionId] || { n: 0, at: at };
    entry.n = Math.min((Number(entry.n) || 0) + 1, 999);
    entry.at = at;
    scope[actionId] = entry;
    memory.scopes[key] = trimScope(scope, Memory.MAX_ACTIONS);
  }
  return Memory.trim(memory);
};

Memory.count = function (memory, snap, actionId) {
  var total = 0;
  var scopes = (memory && typeof memory === "object" && memory.scopes) || {};
  var keys = Memory.scopeKeys(snap);
  for (var k = 0; k < keys.length; k++) {
    var e = scopes[keys[k]] && scopes[keys[k]][actionId];
    if (e) total += Number(e.n) || 0;
  }
  return total;
};

Memory.bonus = function (memory, snap, actionId) {
  var total = 0;
  var scopes = (memory && typeof memory === "object" && memory.scopes) || {};
  var keys = Memory.scopeKeys(snap);
  for (var k = 0; k < keys.length; k++) {
    var e = scopes[keys[k]] && scopes[keys[k]][actionId];
    if (e) total += Math.min(Number(e.n) || 0, Memory.PER_SCOPE_CAP);
  }
  return Math.min(total, Memory.MAX_BONUS);
};

Memory.size = function (memory) {
  var scopes = (memory && memory.scopes) || {};
  return Object.keys(scopes).length;
};

Memory.trackable = function (actionId) {
  if (typeof actionId !== "string") return false;
  if (/^context\./.test(actionId)) return false;
  if (/^memory\./.test(actionId)) return false;
  if (/^packs\./.test(actionId)) return false;
  return true;
};

return Memory;
