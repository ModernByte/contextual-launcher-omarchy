// Contextual Launcher — Action Registry (Omarchy port).
//
// Mirrors noctalia/lib/actions.luau. Normative: docs/DATA-CONTRACTS.md
// (ActionDefinition), docs/PRODUCT.md §4 (actions, risk, preview, undo),
// docs/UX-SPEC.md (preview/confirm, risk levels).
//
// Pure data + risk policy. Execution side effects live in service.qml.

var Actions = {};

Actions.RISK = { safe: "safe", local: "local", modify: "modify",
                 external: "external", critical: "critical" };

// Registry definitions. `priority` is the base score; higher = more relevant.
// requiredContext: field names that must be available (empty = universal).
Actions.defs = [
  { id: "terminal.open", label: "Open terminal in project",
    description: "Open a terminal at the current project root.",
    icon: "terminal", category: "terminal",
    aliases: ["terminal", "open terminal", "console", "shell"],
    riskLevel: "safe", requiredContext: ["project"],
    supportsPreview: false, supportsUndo: false, cancellable: false,
    priority: 90 },
  { id: "file.copy-path", label: "Copy file path",
    description: "Copy the path of the focused file to the clipboard.",
    icon: "copy", category: "file",
    aliases: ["copy path", "file path", "path"],
    riskLevel: "safe", requiredContext: ["file"],
    supportsPreview: false, supportsUndo: false, cancellable: false,
    priority: 85 },
  { id: "git.status", label: "Git status",
    description: "Show the working tree status of the current project.",
    icon: "git", category: "git",
    aliases: ["git status", "status", "changes"],
    riskLevel: "local", requiredContext: ["project"],
    supportsPreview: false, supportsUndo: false, cancellable: true,
    priority: 80 },
  { id: "git.branch", label: "Create branch",
    description: "Create a new branch from the current one.",
    icon: "branch", category: "git",
    aliases: ["branch", "create branch", "new branch"],
    riskLevel: "modify", requiredContext: ["project"],
    supportsPreview: true, supportsUndo: true, cancellable: false,
    priority: 75 },
  { id: "git.open-remote", label: "Open on GitHub",
    description: "Open the current project on GitHub in the browser.",
    icon: "external", category: "browser",
    aliases: ["github", "open github", "repo", "remote"],
    riskLevel: "safe", requiredContext: ["project"],
    supportsPreview: false, supportsUndo: false, cancellable: false,
    priority: 70 },
  { id: "file.open", label: "Open file",
    description: "Open the focused file in the default application.",
    icon: "open", category: "file",
    aliases: ["open file", "open"],
    riskLevel: "safe", requiredContext: ["file"],
    supportsPreview: false, supportsUndo: false, cancellable: false,
    priority: 65 },
  { id: "agent.explain", label: "Ask agent to explain",
    description: "Send the current context to your configured agent for an explanation.",
    icon: "agent", category: "agent",
    aliases: ["explain", "agent explain", "ask agent"],
    riskLevel: "external", requiredContext: ["project"],
    supportsPreview: true, supportsUndo: false, cancellable: true,
    priority: 60 },
  { id: "agent.send", label: "Send selection to agent",
    description: "Send the selected text plus context to your configured agent.",
    icon: "send", category: "agent",
    aliases: ["send", "send to agent", "selection"],
    riskLevel: "external", requiredContext: ["selection"],
    supportsPreview: true, supportsUndo: false, cancellable: true,
    priority: 58 },
  { id: "inbox.capture", label: "Capture to Inbox",
    description: "Save the current snapshot as an inbox item for later triage.",
    icon: "inbox", category: "inbox",
    aliases: ["capture", "inbox", "save to inbox", "note"],
    riskLevel: "modify", requiredContext: [],
    supportsPreview: true, supportsUndo: true, cancellable: false,
    priority: 55 },
  { id: "git.push", label: "Push",
    description: "Push the current branch to its remote.",
    icon: "upload", category: "git",
    aliases: ["push", "git push", "publish"],
    riskLevel: "external", requiredContext: ["project"],
    supportsPreview: true, supportsUndo: false, cancellable: false,
    priority: 50 },
  { id: "context.lock", label: "Lock context",
    description: "Pin the current snapshot so it persists across summons.",
    icon: "lock", category: "context",
    aliases: ["lock", "lock context", "pin context"],
    riskLevel: "safe", requiredContext: [],
    supportsPreview: false, supportsUndo: true, cancellable: false,
    priority: 40 },
  { id: "context.unlock", label: "Unlock context",
    description: "Stop pinning the snapshot; return to live context.",
    icon: "unlock", category: "context",
    aliases: ["unlock", "unlock context"],
    riskLevel: "safe", requiredContext: [],
    supportsPreview: false, supportsUndo: false, cancellable: false,
    priority: 40 },
  { id: "context.refresh", label: "Refresh context",
    description: "Re-take the snapshot from the current live context.",
    icon: "refresh", category: "context",
    aliases: ["refresh", "reload context"],
    riskLevel: "safe", requiredContext: [],
    supportsPreview: false, supportsUndo: false, cancellable: false,
    priority: 40 },
  { id: "memory.reset", label: "Reset action memory",
    description: "Clear per-app/per-project action usage memory.",
    icon: "reset", category: "memory",
    aliases: ["reset memory", "forget memory", "clear memory"],
    riskLevel: "safe", requiredContext: [],
    supportsPreview: false, supportsUndo: false, cancellable: false,
    priority: 30 },
];

Actions.get = function (id) {
  for (var i = 0; i < Actions.defs.length; i++) {
    if (Actions.defs[i].id === id) return Actions.defs[i];
  }
  return null;
};
// reason(): one-line evidence shown under the action label.
Actions.reason = function (def, snap) {
  var f = snap && snap.fields || {};
  var proj = _avail(f.project) ? f.project.value : "—";
  var file = _avail(f.file) ? f.file.value : "—";
  switch (def.id) {
    case "terminal.open": return "Detected project: " + proj;
    case "file.copy-path": return "File: " + file;
    case "git.status": return "Project: " + proj;
    case "git.branch": return "Branch from: " + proj;
    case "git.open-remote": return "Repo: " + proj;
    case "file.open": return "File: " + file;
    case "agent.explain": return "Send project + selection to agent";
    case "agent.send": return "Send selection to agent";
    case "inbox.capture": return "Save snapshot to inbox";
    case "git.push": return "Push project: " + proj;
    case "context.lock": return "Pin current situation";
    case "context.unlock": return "Return to live context";
    case "context.refresh": return "Re-take snapshot";
    case "memory.reset": return "Clear usage memory";
    default: return def.description || "";
  }
};

var _avail = function (f) {
  return f && f.value !== null && f.value !== undefined && f.value !== "";
};

// needsPreview(def, forcePreview): risk policy. Preview mandatory for
// modify/external/critical unless forcePreview (Ctrl+Enter) is set.
Actions.needsPreview = function (def, forcePreview) {
  if (forcePreview) return true;
  var r = def.riskLevel;
  return r === "modify" || r === "external" || r === "critical";
};

Actions.preview = function (def, snap) {
  var fields = snap && snap.fields || {};
  var lines = [];
  var included = [];
  var excluded = [];
  var confirmLabel = def.label;

  switch (def.id) {
    case "git.branch":
      lines = ["New branch: feature/contextual-actions", "Base: main"];
      break;
    case "inbox.capture":
      lines = ["Application: " + (_avail(fields.application) ? fields.application.value : "—"),
               "Project: " + (_avail(fields.project) ? fields.project.value : "—"),
               "File: " + (_avail(fields.file) ? fields.file.value : "—"),
               "URL: " + (_avail(fields.url) ? fields.url.value : "—")];
      included = ["application", "title", "project", "file", "url", "workspace"];
      excluded = ["clipboardText", "selection"];
      break;
    case "agent.explain":
    case "agent.send":
      lines = ["Intent: " + def.label,
               "Snapshot fields: project, file, selection (declared only)",
               "Excluded: environment variables, credentials, other open buffers"];
      included = ["project", "file", "selection", "url"];
      excluded = ["clipboardText", "pid", "class"];
      break;
    case "git.push":
      lines = ["Remote: origin", "Branch: current"];
      included = ["project"];
      excluded = ["credentials", "env"];
      break;
    default:
      lines = [def.label];
  }

  return {
    title: def.label,
    riskLevel: def.riskLevel,
    lines: lines,
    included: included,
    excluded: excluded,
    supportsUndo: !!def.supportsUndo,
    confirmLabel: confirmLabel,
  };
};

return Actions;
