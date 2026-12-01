// Contextual Launcher — Context Snapshot pipeline (Omarchy port).
//
// Mirrors noctalia/lib/context.luau. Pure data + string work; no side effects.
// Normative shapes: docs/DATA-CONTRACTS.md (ContextField, Snapshot).
//
// Confidence belongs to a FIELD of the snapshot, not to an action score.

var Context = {};

Context.emptyFields = function () {
  return {
    application: null,
    title: null,
    class: null,
    pid: null,
    workspace: null,
    output: null,
    project: null,
    file: null,
    url: null,
    selection: null,
    clipboardText: null,
  };
};

Context.field = function (value, source, confidenceState, reason) {
  return {
    value: value === undefined || value === null ? null : value,
    source: source || "compositor",
    confidenceState: confidenceState || "unavailable",
    reason: reason || null,
  };
};

Context.available = function (f) {
  return f && f.value !== null && f.value !== undefined && f.value !== "";
};

Context.deepCopyFields = function (fields) {
  var out = {};
  var keys = [
    "application", "title", "class", "pid", "workspace", "output",
    "project", "file", "url", "selection", "clipboardText",
  ];
  for (var i = 0; i < keys.length; i++) {
    var k = keys[i];
    var f = fields && fields[k];
    out[k] = f ? { value: f.value, source: f.source,
                   confidenceState: f.confidenceState, reason: f.reason }
               : Context.field(null, "compositor", "unavailable", null);
  }
  return out;
};

Context.deepCopyFlags = function (flags) {
  if (!flags) return Context.deriveFlags(null);
  return {
    isBrowser: !!flags.isBrowser,
    isTerminal: !!flags.isTerminal,
    isEditor: !!flags.isEditor,
    isMedia: !!flags.isMedia,
    isPrivate: !!flags.isPrivate,
  };
};

Context.deepCopySnapshot = function (snap) {
  return {
    id: snap.id,
    takenAt: snap.takenAt,
    locked: !!snap.locked,
    fields: Context.deepCopyFields(snap.fields),
    derived: Context.deepCopyFlags(snap.derived),
  };
};

Context.deriveFlags = function (appId) {
  var app = Context.appDisplayName(appId) || "";
  var lower = app.toLowerCase();
  return {
    isBrowser: lower.indexOf("chrome") !== -1 ||
               lower.indexOf("firefox") !== -1 ||
               lower.indexOf("edge") !== -1 ||
               lower.indexOf("chromium") !== -1 ||
               lower.indexOf("safari") !== -1 ||
               lower.indexOf("webkit") !== -1,
    isTerminal: lower.indexOf("alacritty") !== -1 ||
                lower.indexOf("kitty") !== -1 ||
                lower.indexOf("foot") !== -1 ||
                lower.indexOf("gnome-terminal") !== -1 ||
                lower.indexOf("konsole") !== -1 ||
                lower.indexOf("wezterm") !== -1,
    isEditor: lower.indexOf("code") !== -1 ||
              lower.indexOf("codium") !== -1 ||
              lower.indexOf("neovim") !== -1 ||
              lower.indexOf("nvim") !== -1 ||
              lower.indexOf("vim") !== -1 ||
              lower.indexOf("emacs") !== -1 ||
              lower.indexOf("sublime") !== -1 ||
              lower.indexOf("jetbrains") !== -1,
    isMedia: lower.indexOf("spotify") !== -1 ||
             lower.indexOf("vlc") !== -1 ||
             lower.indexOf("mpv") !== -1,
    isPrivate: false,
  };
};
Context.appDisplayName = function (appId) {
  if (!appId) return null;
  var map = {
    "com.microsoft.VSCode": "VS Code",
    "com.vscodium.codium": "VSCodium",
    "org.gnome.Terminal": "Terminal",
    "org.kde.konsole": "Konsole",
  };
  if (map[appId]) return map[appId];
  var parts = appId.split(".");
  var last = parts[parts.length - 1];
  return last.charAt(0).toUpperCase() + last.slice(1);
};

Context.isUrl = function (value) {
  if (typeof value !== "string") return false;
  return /^https?:\/\//i.test(value);
};

Context.header = function (snapOrFields) {
  var fields = snapOrFields.fields || snapOrFields;
  var app = Context.available(fields.application) ? fields.application.value : "";
  var title = Context.available(fields.title) ? fields.title.value : "";
  var project = Context.available(fields.project) ? fields.project.value : "";
  if (app && title) return app + " · " + title;
  if (app && project) return app + " · " + project;
  if (app) return app;
  return "";
};

Context.hasContext = function (snap) {
  var f = snap.fields;
  return Context.available(f.project) ||
         Context.available(f.file) ||
         Context.available(f.url);
};

Context.weakest = function (fields, required) {
  var rank = { verified: 3, inferred: 2, unavailable: 1 };
  var list = required && required.length ? required :
    ["application", "title", "class", "pid", "workspace", "output",
     "project", "file", "url", "selection", "clipboardText"];
  var best = 3;
  var any = false;
  for (var i = 0; i < list.length; i++) {
    var f = fields[list[i]];
    if (f && Context.available(f)) {
      any = true;
      var r = rank[f.confidenceState] || 1;
      if (r < best) best = r;
    }
  }
  if (!any) return "unavailable";
  if (best === 3) return "verified";
  if (best === 2) return "inferred";
  return "unavailable";
};

Context.parseTitle = function (title, appSuffix) {
  if (!title) return { project: null, file: null };
  var t = title;
  if (appSuffix && t.indexOf(appSuffix) !== -1) {
    t = t.replace(appSuffix, "").replace(/[\s\-|:]+$/, "").replace(/^[\s\-|:]+/, "");
  }
  var parts = t.split(/[\s\-|:]+/).filter(function (p) { return p && p.length > 0; });
  var file = null;
  var project = null;
  for (var i = parts.length - 1; i >= 0; i--) {
    var p = parts[i];
    if (Context.looksFile(p)) { file = p; break; }
  }
  for (var i = parts.length - 1; i >= 0; i--) {
    if (parts[i] !== file) { project = parts[i]; break; }
  }
  return { project: project, file: file };
};

Context.looksFile = function (name) {
  if (!name || name.length < 2 || name.length > 40) return false;
  if (name.indexOf(" ") !== -1 || name.indexOf(":") !== -1) return false;
  var m = name.match(/\.([A-Za-z0-9]{1,5})$/);
  if (!m) return false;
  var base = name.slice(0, name.lastIndexOf("."));
  return /[A-Za-z]/.test(base);
};


Context.unavailable = function (reason, source) {
  return { value: null, source: source || "compositor", confidenceState: "unavailable", reason: reason || null };
};

Context.basename = function (path) {
  if (path === null || path === undefined) return null;
  var s = String(path).replace(/\/+$/, "");
  var m = s.match(/([^\/]+)$/);
  return m ? m[1] : s;
};

Context.dirname = function (path) {
  if (path === null || path === undefined) return null;
  var s = String(path).replace(/\/+$/, "");
  var m = s.match(/^(.*)\/[^\/]*$/);
  if (!m || m[1] === "") return "/";
  return m[1];
};

Context.trim = function (s) {
  if (s === null || s === undefined) return "";
  return String(s).replace(/^\s+/, "").replace(/\s+$/, "");
};

Context.splitLines = function (s) {
  var out = [];
  if (s === null || s === undefined) return out;
  String(s).split(/\r?\n/).forEach(function (line) {
    if (line !== "") out.push(line);
  });
  return out;
};

Context.domain = function (url) {
  if (url === null || url === undefined) return null;
  var m = String(url).match(/^https?:\/\/([^\/]+)/);
  return m ? m[1] : String(url);
};

Context.shellQuote = function (s) {
  return "'" + String(s).replace(/'/g, "'\\''") + "'";
};

Context.hash = function (s) {
  var h = 5381;
  s = String(s || "");
  for (var i = 0; i < s.length; i++) h = ((h * 33) + s.charCodeAt(i)) >>> 0;
  return h;
};

Context.parseTitleDir = function (title) {
  if (!title) return null;
  var t = String(title);
  var m = t.match(/(~~\/[\w.\-\/]+)/) || t.match(/(\/[\w][\w.\-\/]*)/);
  if (!m) return null;
  var cand = m[1];
  if (cand.charAt(0) !== "/" && cand.indexOf("~/") !== 0) return null;
  return cand;
};

Context.normalizeRemote = function (url) {
  if (url === null || url === undefined) return null;
  var s = Context.trim(url);
  if (s === "") return null;
  var m = s.match(/^git@([^:]+):(.+)$/);
  if (m) s = "https://" + m[1] + "/" + m[2];
  m = s.match(/^ssh:\/\/git@([^\/]+)\/(.+)$/);
  if (m) s = "https://" + m[1] + "/" + m[2];
  s = s.replace(/^git:\/\//, "https://");
  s = s.replace(/\.git$/, "");
  if (/^https?:\/\//.test(s)) return s;
  return null;
};

Context.validateLocked = function (snap, fileExists) {
  var f = snap.fields;
  if (Context.available(f.project)) {
    if (typeof fileExists === "function" && !fileExists(String(f.project.value))) return [false, "project closed"];
  }
  if (Context.available(f.file)) {
    if (typeof fileExists === "function" && !fileExists(String(f.file.value))) return [false, "file missing"];
  }
  return [true, null];
};

return Context;
