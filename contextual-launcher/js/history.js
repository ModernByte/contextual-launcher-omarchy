// Contextual Launcher — situation history + Context Diff (Omarchy port).

var History = {};

var TRACKED = ["project", "file", "url", "application"];

function value(field) {
  if (field && field.value !== null && field.value !== undefined && field.value !== "" &&
      field.confidenceState !== "unavailable") return String(field.value);
  return null;
}

History.snapshotForRestore = function (snap) {
  var copy = JSON.parse(JSON.stringify(snap));
  copy.locked = true;
  copy.fields.clipboardText = Context.unavailable("not stored in history", "user");
  copy.fields.selection = Context.unavailable("not stored in history", "user");
  return copy;
};

History.record = function (snap) {
  var fields = snap.fields || {};
  var rec = {
    id: snap.id,
    takenAt: snap.takenAt,
    application: value(fields.application),
    project: value(fields.project),
    file: value(fields.file),
    url: value(fields.url),
    workspace: value(fields.workspace),
  };
  rec.snapshot = History.snapshotForRestore(snap);
  rec.key = rec.project || rec.file || rec.url || "global";
  return rec;
};

History.find = function (list, id) {
  for (var i = 0; i < (list || []).length; i++) if (list[i].id === id) return list[i];
  return null;
};

History.key = function (record) { return (record && record.key) || (record && (record.project || record.file || record.url)) || "global"; };

History.keyForSnapshot = function (snap) {
  var fields = (snap && snap.fields) || {};
  return value(fields.project) || value(fields.file) || value(fields.url) || "global";
};

History.same = function (a, b) {
  if (!a || !b) return false;
  for (var i = 0; i < TRACKED.length; i++) {
    if (a[TRACKED[i]] !== b[TRACKED[i]]) return false;
  }
  return true;
};

History.push = function (list, record, limit) {
  limit = Math.max(1, Math.floor(limit || 20));
  var out = [record];
  var source = list || [];
  var start = (source.length > 0 && History.same(source[0], record)) ? 1 : 0;
  for (var i = start; i < source.length; i++) {
    if (out.length >= limit) break;
    out.push(source[i]);
  }
  return out;
};

History.previous = function (list, record) {
  var key = History.key(record);
  for (var i = 0; i < (list || []).length; i++) {
    if (list[i].id !== record.id && History.key(list[i]) === key) return list[i];
  }
  return null;
};

History.label = function (record) {
  if (!record) return null;
  var parts = [];
  if (record.project) parts.push(Context.basename(record.project));
  if (record.file) parts.push(Context.basename(record.file));
  if (record.url) parts.push(Context.domain(record.url));
  if (parts.length === 0) parts.push(record.application || "No project context");
  return parts.join(" / ");
};

function short(name, v) {
  if (v === null || v === undefined) return "none";
  if (name === "project" || name === "file") return Context.basename(v);
  if (name === "url") return Context.domain(v);
  return v;
}

History.diff = function (previous, current) {
  if (!previous || !current) return null;
  var changes = [];
  var names = ["project", "file", "url", "application", "workspace"];
  for (var i = 0; i < names.length; i++) {
    var name = names[i];
    var before = previous[name], after = current[name];
    if (before !== after) {
      changes.push(name + ": " + short(name, before) + " → " + short(name, after));
    }
  }
  if (changes.length === 0) return null;
  return { previous: History.label(previous), current: History.label(current), changes: changes };
};

return History;
