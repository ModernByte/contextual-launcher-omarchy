.pragma library

// Contextual Launcher — context snapshot pipeline (Omarchy port).
//
// Mirrors noctalia/lib/context.luau. Pure data + string work: no host access,
// no side effects. Normative shapes: docs/DATA-CONTRACTS.md (ContextField,
// Snapshot).
//
// Confidence belongs to a FIELD of the snapshot, never to an action score.

var CONF_RANK = { verified: 3, inferred: 2, unavailable: 1 };

var APP_NAMES = {
    "google-chrome": "Google Chrome",
    "google-chrome-beta": "Google Chrome",
    "chromium": "Chromium",
    "firefox": "Firefox",
    "brave-browser": "Brave",
    "microsoft-edge": "Edge",
    "zen": "Zen",
    "vivaldi-stable": "Vivaldi",
    "com.mitchellh.ghostty": "Ghostty",
    "org.wezfurlong.wezterm": "WezTerm",
    "Alacritty": "Alacritty",
    "kitty": "Kitty",
    "foot": "foot",
    "org.gnome.Console": "Console",
    "org.gnome.Terminal": "Terminal",
    "konsole": "Konsole",
    "code": "VS Code",
    "code-oss": "VS Code",
    "com.microsoft.VSCode": "VS Code",
    "codium": "VSCodium",
    "com.vscodium.codium": "VSCodium",
    "cursor": "Cursor",
    "zed": "Zed",
    "dev.zed.Zed": "Zed",
    "neovide": "Neovide",
    "org.gnome.Nautilus": "Files",
    "org.telegram.desktop": "Telegram",
    "discord": "Discord",
    "Slack": "Slack",
    "Spotify": "Spotify",
};

var EDITOR_APPS = {
    code: true, "code-oss": true, codium: true, cursor: true,
    "com.microsoft.VSCode": true, "com.vscodium.codium": true,
    zed: true, "dev.zed.Zed": true, neovide: true, neovim: true,
    nvim: true, emacs: true, sublime_text: true, helix: true,
};

var TERMINAL_APPS = {
    "com.mitchellh.ghostty": true, "org.wezfurlong.wezterm": true,
    Alacritty: true, kitty: true, foot: true, "org.gnome.Console": true,
    "org.gnome.Terminal": true, konsole: true, xterm: true, tilix: true,
    terminator: true, "dev.warp.Warp": true,
};

var BROWSER_APPS = {
    "google-chrome": true, "google-chrome-beta": true, chromium: true,
    firefox: true, "brave-browser": true, "microsoft-edge": true,
    zen: true, "vivaldi-stable": true, "org.mozilla.firefox": true,
};

var PRIVATE_APPS = {
    bitwarden: true, "com.bitwarden.desktop": true,
    keepassxc: true, "1password": true, "com.onepassword": true,
    "org.keepassxc.KeePassXC": true,
};

var APP_SUFFIXES = [
    "Visual Studio Code", "VSCodium", "Cursor", "Zed", "Neovide",
    "Sublime Text", "IntelliJ IDEA", "Neovim", "Emacs",
];

var FIELD_NAMES = [
    "application", "title", "class", "pid", "workspace", "output",
    "project", "file", "url", "selection", "clipboardText",
];

function field(value, source, confidenceState, reason) {
    return {
        value: value === undefined ? null : value,
        source: source || "compositor",
        confidenceState: confidenceState || "unavailable",
        reason: reason || null,
    };
}

function unavailable(reason, source) {
    return {
        value: null,
        source: source || "compositor",
        confidenceState: "unavailable",
        reason: reason || null,
    };
}

// A field is usable only when it carries a value AND is not declared
// unavailable: an extractor that says "I could not read this" is never
// silently promoted to context.
function available(f) {
    return !!f && f.value !== null && f.value !== undefined && f.value !== ""
        && f.confidenceState !== "unavailable";
}

function emptyFields() {
    return {
        application: unavailable("no focused window"),
        title: unavailable("no focused window"),
        "class": unavailable("no focused window"),
        pid: unavailable("no focused window"),
        workspace: unavailable("no workspace"),
        output: unavailable("no output"),
        project: unavailable("not resolved"),
        file: unavailable("not resolved"),
        url: unavailable("no url"),
        selection: unavailable("selection API unavailable"),
        clipboardText: unavailable("clipboard empty"),
    };
}

function deepCopyFields(fields) {
    var out = {};
    for (var i = 0; i < FIELD_NAMES.length; i++) {
        var name = FIELD_NAMES[i];
        var f = fields && fields[name];
        out[name] = f
            ? { value: f.value, source: f.source,
                confidenceState: f.confidenceState, reason: f.reason }
            : unavailable("not resolved");
    }
    return out;
}

function deepCopyFlags(flags) {
    if (!flags) return deriveFlags(null);
    return {
        isBrowser: !!flags.isBrowser,
        isTerminal: !!flags.isTerminal,
        isEditor: !!flags.isEditor,
        isMedia: !!flags.isMedia,
        isPrivate: !!flags.isPrivate,
    };
}

function deepCopySnapshot(snap) {
    return {
        id: snap.id,
        takenAt: snap.takenAt,
        locked: !!snap.locked,
        fields: deepCopyFields(snap.fields),
        derived: deepCopyFlags(snap.derived),
    };
}

// UI-family flags come from the window class, so an action can be advertised
// for the right window class without reading the registry.
function deriveFlags(windowClass) {
    var c = windowClass || "";
    return {
        isBrowser: BROWSER_APPS[c] === true,
        isTerminal: TERMINAL_APPS[c] === true,
        isEditor: EDITOR_APPS[c] === true,
        isMedia: c === "mpv" || c === "vlc" || c === "Spotify",
        isPrivate: PRIVATE_APPS[c] === true,
    };
}

function appDisplayName(windowClass) {
    if (windowClass === null || windowClass === undefined || windowClass === "") {
        return "Unknown application";
    }
    return APP_NAMES[windowClass] || windowClass;
}

function isAbsolutePath(value) {
    if (value === null || value === undefined) return false;
    var s = String(value);
    return s.charAt(0) === "/" || s.slice(0, 2) === "~/";
}

function isUrl(value) {
    if (value === null || value === undefined) return false;
    return /^https?:\/\/\S+$/.test(String(value));
}

// One-line header plus its weakest confidence: "app · file · project" from the
// fields that actually exist. "No project context" is a real state, not an
// empty string, so the overlay can say why the list is thin.
function header(snap) {
    var f = (snap && snap.fields) || {};
    var app = available(f.application) ? String(f.application.value) : null;
    var file = available(f.file) ? basename(f.file.value) : null;
    var proj = available(f.project) ? basename(f.project.value) : null;
    var url = available(f.url) ? domain(f.url.value) : null;

    if (!file && !proj && !url) {
        return {
            text: "No project context",
            confidenceState: "unavailable",
            reason: "no project, file or url",
        };
    }

    var parts = [];
    if (app) parts.push(app);
    if (file) parts.push(file);
    else if (url) parts.push(url);
    if (proj) parts.push(proj);

    var present = [];
    var names = ["file", "project", "url"];
    for (var i = 0; i < names.length; i++) {
        if (available(f[names[i]])) present.push(names[i]);
    }
    var conf = weakest(f, present);
    var reason = null;
    if (conf === "inferred") {
        for (var j = 0; j < present.length; j++) {
            var field = f[present[j]];
            if (field && field.confidenceState === "inferred") {
                reason = field.reason;
                break;
            }
        }
    }
    return { text: parts.join(" · "), confidenceState: conf, reason: reason };
}

// "Context" means a target actions can bind to, not just a focused app.
function hasContext(snap) {
    if (!snap) return false;
    var f = snap.fields || {};
    return available(f.project) || available(f.file) || available(f.url);
}

// The weakest confidence among the fields an action actually needs. No names
// means "no specific requirement" (a universal command) and is verified by
// definition, so an empty context still offers something to run.
function weakest(fields, required) {
    var names = required || [];
    if (names.length === 0) return "verified";
    var worst = "verified";
    for (var i = 0; i < names.length; i++) {
        var f = fields ? fields[names[i]] : null;
        var state = (f && f.confidenceState) || "unavailable";
        if ((CONF_RANK[state] || 0) < (CONF_RANK[worst] || 0)) worst = state;
    }
    return worst;
}

// Returns { project, file }. Both may be null: the result is an inference from
// the window title only and callers must mark it as such.
function parseTitle(title) {
    if (title === null || title === undefined || title === "") {
        return { project: null, file: null };
    }
    var t = String(title);

    // A path embedded in the title is the strongest signal.
    var match = t.match(/(\/[\w._\-\/]+\.[\w]+)/);
    if (match && isAbsolutePath(match[1])) {
        return { project: basename(dirname(match[1])), file: match[1] };
    }

    var separator = " — ";
    if (t.indexOf(separator) === -1) separator = " – ";
    if (t.indexOf(separator) === -1) separator = " - ";

    var parts = [];
    if (t.indexOf(separator) !== -1) {
        var pieces = t.split(separator);
        for (var i = 0; i < pieces.length; i++) {
            var piece = trim(pieces[i]);
            if (piece !== "") parts.push(piece);
        }
    } else {
        parts = [t];
    }

    // Drop a trailing application name ("file.cs - project - Visual Studio Code").
    var droppedAppSuffix = false;
    if (parts.length > 1) {
        for (var a = 0; a < APP_SUFFIXES.length; a++) {
            if (parts[parts.length - 1] === APP_SUFFIXES[a]) {
                parts.pop();
                droppedAppSuffix = true;
                break;
            }
        }
    }

    if (parts.length >= 2) {
        if (looksFile(parts[0])) return { project: parts[1], file: parts[0] };
        if (looksFile(parts[parts.length - 1])) {
            return { project: parts[0], file: parts[parts.length - 1] };
        }
        // No file in the title. With an app suffix dropped, the project is the
        // last remaining part; otherwise keep the historical first-part guess.
        return {
            project: droppedAppSuffix ? parts[parts.length - 1] : parts[0],
            file: null,
        };
    }

    var only = parts[0];
    if (only && looksFile(only)) return { project: null, file: only };
    return { project: null, file: null };
}

function looksFile(value) {
    if (!value) return false;
    var match = String(value).match(/^(.*)\.([A-Za-z0-9]+)$/);
    if (!match) return false;
    var name = match[1];
    var ext = match[2];
    if (ext.length < 1 || ext.length > 5) return false;
    // A version-like token ("1.148.0") is not a file: an extension has letters.
    if (!/[A-Za-z]/.test(ext)) return false;
    if (/[\s:]/.test(name)) return false;
    return String(value).indexOf("/") === -1;
}

function basename(path) {
    if (path === null || path === undefined) return null;
    var s = String(path).replace(/\/+$/, "");
    var match = s.match(/([^\/]+)$/);
    return match ? match[1] : s;
}

function dirname(path) {
    if (path === null || path === undefined) return null;
    var s = String(path).replace(/\/+$/, "");
    var match = s.match(/^(.*)\/[^\/]*$/);
    if (!match || match[1] === "") return "/";
    return match[1];
}

function trim(value) {
    if (value === null || value === undefined) return "";
    return String(value).replace(/^\s+/, "").replace(/\s+$/, "");
}

function splitLines(text) {
    var out = [];
    if (text === null || text === undefined) return out;
    var lines = String(text).split(/\r?\n/);
    for (var i = 0; i < lines.length; i++) {
        if (lines[i] !== "") out.push(lines[i]);
    }
    return out;
}

function domain(url) {
    if (url === null || url === undefined) return null;
    var match = String(url).match(/^https?:\/\/([^\/]+)/);
    return match ? match[1] : String(url);
}

// argv elements only, never a shell string built from user data.
function shellQuote(value) {
    return "'" + String(value).replace(/'/g, "'\\''") + "'";
}

function hash(value) {
    var h = 5381;
    var s = String(value || "");
    for (var i = 0; i < s.length; i++) h = ((h * 33) + s.charCodeAt(i)) % 4294967296;
    return h;
}

// A terminal title usually carries the shell's directory ("~/DEV/app - fish",
// "user@host: /srv/app"). It is only a hint: the caller still has to verify
// that it exists and is a repository. A file path is returned as-is too, so
// `git -C <file>` fails and the caller falls back instead of guessing.
function parseTitleDir(title) {
    if (title === null || title === undefined || title === "") return null;
    var t = String(title);
    var match = t.match(/(~\/[\w._\-\/]+)/) || t.match(/(\/\w[\w._\-\/]*)/);
    if (!match) return null;
    return isAbsolutePath(match[1]) ? match[1] : null;
}

function normalizeRemote(url) {
    if (url === null || url === undefined) return null;
    var s = trim(url);
    if (s === "") return null;
    var match = s.match(/^git@([^:]+):(.+)$/);
    if (match) {
        s = "https://" + match[1] + "/" + match[2];
    } else {
        match = s.match(/^ssh:\/\/git@([^\/]+)\/(.+)$/);
        if (match) s = "https://" + match[1] + "/" + match[2];
    }
    s = s.replace(/^git:\/\//, "https://").replace(/\.git$/, "");
    if (/^https?:\/\//.test(s)) return s;
    return null;
}

// A locked snapshot is a preference, not a time machine: if the project or the
// file disappeared while the overlay was closed, the lock is stale and the
// overlay says so instead of pretending the situation is current.
function validateLocked(snap, pathExists) {
    var fields = (snap && snap.fields) || {};
    if (typeof pathExists === "function") {
        if (available(fields.project) && !pathExists(String(fields.project.value))) {
            return { valid: false, reason: "Project is gone" };
        }
        if (available(fields.file) && !pathExists(String(fields.file.value))) {
            return { valid: false, reason: "File is gone" };
        }
    }
    return { valid: true, reason: null };
}