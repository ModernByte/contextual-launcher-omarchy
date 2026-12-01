.pragma library

// Contextual Launcher — action registry (Omarchy port).
//
// Mirrors noctalia/lib/actions.luau. Definitions are DATA and the risk policy is
// pure; execution lives in service.qml, which is the only side-effect owner.
// Normative: docs/DATA-CONTRACTS.md (ActionDefinition), docs/PRODUCT.md §4,
// docs/UX-SPEC.md (preview/confirm, risk levels).

.import "context.js" as Context

var RISK = {
    safe: "safe",
    local: "local",
    modify: "modify",
    external: "external",
    critical: "critical",
};

// `priority` is the base score; `app` only widens a small bonus when the
// focused application family matches. Order here is the canonical registry
// order of the shared spec - do not invent actions.
var CORE_DEFS = [
    {
        id: "file.copy-path",
        label: "Copy file path",
        description: "Copy the current file's path",
        icon: "copy",
        category: "file",
        aliases: ["copy path", "path", "copy file path"],
        riskLevel: "safe",
        requiredContext: ["file"],
        supportsPreview: false,
        supportsUndo: true,
        cancellable: false,
        priority: 95,
        app: "editor",
    },
    {
        id: "file.open",
        label: "Open file",
        description: "Open the current file with its default application",
        icon: "file",
        category: "file",
        aliases: ["open", "open file"],
        riskLevel: "local",
        requiredContext: ["file"],
        supportsPreview: false,
        supportsUndo: false,
        cancellable: false,
        priority: 80,
        app: "editor",
    },
    {
        id: "file.reveal",
        label: "Show in folder",
        description: "Open the file's folder",
        icon: "folder",
        category: "file",
        aliases: ["reveal", "folder", "show in folder"],
        riskLevel: "local",
        requiredContext: ["file"],
        supportsPreview: false,
        supportsUndo: false,
        cancellable: false,
        priority: 70,
        app: "editor",
    },
    {
        id: "project.copy-path",
        label: "Copy project path",
        description: "Copy the detected project root",
        icon: "copy",
        category: "project",
        aliases: ["copy project", "project path"],
        riskLevel: "safe",
        requiredContext: ["project"],
        supportsPreview: false,
        supportsUndo: true,
        cancellable: false,
        priority: 60,
    },
    {
        id: "git.status",
        label: "Git status",
        description: "Show the working tree status",
        icon: "git-branch",
        category: "git",
        aliases: ["status", "git status", "changes"],
        riskLevel: "local",
        requiredContext: ["project"],
        supportsPreview: false,
        supportsUndo: false,
        cancellable: false,
        priority: 88,
        app: "editor",
    },
    {
        id: "git.open-remote",
        label: "Open on GitHub",
        description: "Open the project's origin remote in the browser",
        icon: "brand-github",
        category: "git",
        aliases: ["github", "open on github", "remote", "repo"],
        riskLevel: "safe",
        requiredContext: ["project"],
        supportsPreview: false,
        supportsUndo: false,
        cancellable: false,
        priority: 84,
    },
    {
        id: "git.push",
        label: "Push",
        description: "Push the current branch to its remote",
        icon: "upload",
        category: "git",
        aliases: ["push", "git push", "publish"],
        riskLevel: "external",
        requiredContext: ["project"],
        supportsPreview: true,
        supportsUndo: false,
        cancellable: false,
        priority: 48,
    },
    {
        id: "url.open",
        label: "Open URL",
        description: "Open the detected URL in the browser",
        icon: "external-link",
        category: "url",
        aliases: ["open url", "browser", "link"],
        riskLevel: "safe",
        requiredContext: ["url"],
        supportsPreview: false,
        supportsUndo: false,
        cancellable: false,
        priority: 92,
        app: "browser",
    },
    {
        id: "url.copy",
        label: "Copy URL",
        description: "Copy the detected URL",
        icon: "copy",
        category: "url",
        aliases: ["copy url", "copy link"],
        riskLevel: "safe",
        requiredContext: ["url"],
        supportsPreview: false,
        supportsUndo: true,
        cancellable: false,
        priority: 82,
        app: "browser",
    },
    {
        id: "terminal.open-project",
        label: "Open terminal here",
        description: "Open a terminal at the project root",
        icon: "terminal-2",
        category: "terminal",
        aliases: ["terminal here", "open terminal here", "cwd"],
        riskLevel: "safe",
        requiredContext: ["project"],
        supportsPreview: false,
        supportsUndo: false,
        cancellable: false,
        priority: 78,
        app: "terminal",
    },
    {
        id: "terminal.open",
        label: "Open terminal",
        description: "Open a terminal",
        icon: "terminal-2",
        category: "terminal",
        aliases: ["terminal", "term", "shell", "open terminal"],
        riskLevel: "safe",
        requiredContext: [],
        supportsPreview: false,
        supportsUndo: false,
        cancellable: false,
        priority: 20,
    },
    {
        id: "inbox.capture",
        label: "Capture to Inbox",
        description: "Save this situation to the local Inbox",
        icon: "inbox",
        category: "inbox",
        aliases: ["inbox", "capture", "save", "note"],
        riskLevel: "modify",
        requiredContext: [],
        supportsPreview: true,
        supportsUndo: true,
        cancellable: false,
        priority: 30,
    },
    {
        id: "context.refresh",
        label: "Refresh context",
        description: "Take a new snapshot of the current situation",
        icon: "refresh",
        category: "context",
        aliases: ["refresh", "reload context", "rescan"],
        riskLevel: "safe",
        requiredContext: [],
        supportsPreview: false,
        supportsUndo: false,
        cancellable: false,
        priority: 10,
    },
    {
        id: "context.lock",
        label: "Lock context",
        description: "Keep this snapshot for the next summon",
        icon: "lock",
        category: "context",
        aliases: ["lock", "pin context"],
        riskLevel: "safe",
        requiredContext: [],
        supportsPreview: false,
        supportsUndo: false,
        cancellable: false,
        priority: 8,
    },
    {
        id: "context.unlock",
        label: "Unlock context",
        description: "Return to the live situation",
        icon: "lock-open",
        category: "context",
        aliases: ["unlock", "unpin context"],
        riskLevel: "safe",
        requiredContext: [],
        supportsPreview: false,
        supportsUndo: false,
        cancellable: false,
        priority: 8,
    },
    {
        id: "memory.reset",
        label: "Reset action memory",
        description: "Forget which actions you repeat per app and project",
        icon: "trash",
        category: "memory",
        aliases: ["reset memory", "action memory", "forget usage", "clear memory"],
        riskLevel: "local",
        requiredContext: [],
        supportsPreview: false,
        supportsUndo: false,
        cancellable: false,
        priority: 2,
    },
    {
        id: "agent.explain",
        label: "Prepare handoff: explain",
        description: "Preview and copy a Task Handoff (intent: explain) for your agent",
        icon: "arrow-up-right",
        category: "agent",
        aliases: ["explain", "agent explain", "ask agent", "handoff explain"],
        riskLevel: "external",
        requiredContext: ["project"],
        supportsPreview: true,
        supportsUndo: true,
        cancellable: false,
        priority: 40,
        app: "editor",
    },
    {
        id: "agent.send",
        label: "Prepare handoff: review",
        description: "Preview and copy a Task Handoff (intent: review) for your agent",
        icon: "send",
        category: "agent",
        aliases: ["send", "send to agent", "handoff review", "review file"],
        riskLevel: "external",
        requiredContext: ["file"],
        supportsPreview: true,
        supportsUndo: true,
        cancellable: false,
        priority: 38,
        app: "editor",
    },
];

// Task Handoff (PRODUCT.md §9): a structured payload, never a raw dump. Only
// declared snapshot fields that actually exist are included; credentials,
// environment variables and unrelated buffers are excluded by default.
var HANDOFF_EXCLUDED = [
    "clipboard text",
    "environment variables",
    "credentials",
    "other open files",
];

var HANDOFF_FIELDS = ["application", "title", "project", "file", "url", "workspace"];

var _packDefs = [];

// Registry = core + registered packs. A pack can never replace a core action or
// another pack (the service only registers validated, namespaced packs).
function defs() {
    return CORE_DEFS.concat(_packDefs);
}

function registerPacks(packDefs) {
    var known = {};
    for (var i = 0; i < CORE_DEFS.length; i++) known[CORE_DEFS[i].id] = true;
    var added = [];
    for (var j = 0; j < (packDefs || []).length; j++) {
        var def = packDefs[j];
        if (def && !known[def.id]) {
            known[def.id] = true;
            added.push(def);
        }
    }
    _packDefs = added;
    return added.length;
}

function get(id) {
    for (var i = 0; i < CORE_DEFS.length; i++) {
        if (CORE_DEFS[i].id === id) return CORE_DEFS[i];
    }
    for (var j = 0; j < _packDefs.length; j++) {
        if (_packDefs[j].id === id) return _packDefs[j];
    }
    return null;
}

// One-line evidence under the label: what the snapshot actually contributed.
function reason(def, snap) {
    var f = (snap && snap.fields) || {};
    if (def.pack) return "From pack: " + (def.packName || "local");
    if (def.category === "file" && Context.available(f.file)) {
        return "Detected file: " + Context.basename(f.file.value);
    }
    if (def.category === "url" && Context.available(f.url)) {
        return "Clipboard URL: " + Context.domain(f.url.value);
    }
    if ((def.category === "project" || def.category === "git" || def.category === "terminal")
            && Context.available(f.project)) {
        return "Detected project: " + Context.basename(f.project.value);
    }
    if (def.category === "agent") {
        if (Context.available(f.project)) {
            return "Task Handoff for " + Context.basename(f.project.value);
        }
        return "Task Handoff";
    }
    return "Universal command";
}

// Risk policy: safe/local run immediately unless the user explicitly asks for a
// preview (Ctrl+Return). Everything that mutates or leaves the machine always
// previews. Pure, so the harness can check it without a host.
function needsPreview(def, forcePreview) {
    if (forcePreview === true) return true;
    return def.riskLevel === "modify"
        || def.riskLevel === "external"
        || def.riskLevel === "critical";
}

function handoff(def, snap) {
    var f = (snap && snap.fields) || {};
    var intent = def.id === "agent.explain" ? "explain" : "review";
    var out = ["Task Handoff", "Intent: " + intent, "Snapshot:"];
    var included = [];
    for (var i = 0; i < HANDOFF_FIELDS.length; i++) {
        var name = HANDOFF_FIELDS[i];
        if (Context.available(f[name])) {
            out.push("  " + name + ": " + String(f[name].value));
            included.push(name);
        }
    }
    if (included.length === 0) out.push("  (no declared fields available)");
    if (Context.available(f.selection)) {
        out.push("Selection:");
        out.push(String(f.selection.value));
        included.push("selection");
    }
    out.push("Constraints: " + HANDOFF_EXCLUDED.join(", ") + " excluded");
    out.push("Expected result: " + intent);
    return { text: out.join("\n"), included: included };
}

// Preview: what will run, what it touches, what it never touches.
function preview(def, snap) {
    var lines = [];
    var included = [];
    var excluded = [];
    var fields = (snap && snap.fields) || {};

    if (def.id === "git.push") {
        lines = [
            "Project    " + (_value(fields.project) || "unknown project"),
            "Command    git push",
            "Branch     current branch",
            "Remote     origin",
        ];
        included = ["project path", "current branch", "commit history"];
        excluded = ["environment variables", "credentials", "other open files"];
    } else if (def.id === "inbox.capture") {
        lines = [
            "Application  " + (_value(fields.application) || "—"),
            "Project      " + (_value(fields.project) || "—"),
            "File         " + (_value(fields.file) || "—"),
            "URL          " + (_value(fields.url) || "—"),
        ];
        included = ["application", "project", "file", "url", "workspace", "timestamp"];
        excluded = ["clipboard text", "selection", "environment variables", "credentials"];
    } else if (def.id === "agent.explain" || def.id === "agent.send") {
        var payload = handoff(def, snap);
        lines = Context.splitLines(payload.text);
        included = payload.included;
        excluded = HANDOFF_EXCLUDED.slice();
    } else if (def.pack && def.command) {
        lines = [
            "Pack       " + (def.packName || "local"),
            "Command    " + (def.command.argv || []).join(" "),
            "Runs in    " + (def.command.terminal ? "a terminal" : "the background"),
            "Risk       " + def.riskLevel,
        ];
        included = (def.requiredContext || []).filter(function (name) {
            return Context.available(fields[name]);
        });
    } else {
        lines = [def.description || def.label];
    }

    return {
        actionId: def.id,
        title: def.label,
        riskLevel: def.riskLevel,
        lines: lines,
        included: included,
        excluded: excluded,
        supportsUndo: def.supportsUndo === true,
        confirmLabel: def.id === "git.push" ? "Push" : def.label,
    };
}

function _value(field) {
    return Context.available(field) ? String(field.value) : null;
}