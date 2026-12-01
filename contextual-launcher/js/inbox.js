// Contextual Launcher — Inbox helpers (Omarchy port).

var Inbox = {};

Inbox.MAX = 50;

Inbox.sanitize = function (raw) {
  if (!Array.isArray(raw)) return [];
  var out = [];
  for (var i = 0; i < raw.length && out.length < Inbox.MAX; i++) {
    var item = raw[i];
    if (item && typeof item === "object" && item.id) out.push(item);
  }
  return out;
};

Inbox.capture = function (snap) {
  var fields = (snap && snap.fields) || {};
  function v(n) {
    var f = fields[n];
    if (f && f.value !== null && f.value !== undefined && f.value !== "" && f.confidenceState !== "unavailable") return f.value;
    return null;
  }
  return {
    id: "inbox-" + (snap.id || Date.now()),
    takenAt: snap.takenAt || Date.now(),
    application: v("application"),
    project: v("project"),
    file: v("file"),
    url: v("url"),
    workspace: v("workspace"),
  };
};

return Inbox;
