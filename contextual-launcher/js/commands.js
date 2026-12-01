.pragma library

// Contextual Launcher — command plans (Omarchy port).
//
// Mirrors the execution dispatch of noctalia/lib/actions.luau, but stays pure:
// it decides WHAT would run (argv, cwd, timeout, target) and never runs
// anything. service.qml hands the plan to the host port, which is the only
// place that can spawn a process or touch the clipboard.
//
// Every argv element is a separate string - no shell string is ever built from
// snapshot data. Terminal commands are the single exception, and there every
// interpolated value goes through Context.shellQuote.
//
// Normative: docs/DATA-CONTRACTS.md (Execution API), docs/PRODUCT.md §4.

.import "context.js" as Context
.import "actions.js" as Actions

// A long diff is capped so the preview/result never becomes a wall of text.
var MAX_DIFF_LINES = 60;

function _field(snap, name) {
    var f = snap && snap.fields ? snap.fields[name] : null;
    return Context.available(f) ? String(f.value) : null;
}

// A required field that is not there is a first-class outcome: the caller says
// which context is missing instead of running a command with an empty argv.
function missing(name) {
    return {
        kind: "missing",
        context: name,
        message: "Missing context: " + name,
    };
}

function unsupported(actionId) {
    return {
        kind: "unsupported",
        message: "Action has no implementation: " + actionId,
    };
}

function _exec(argv, timeout) {
    return { kind: "exec", argv: argv, timeout: timeout || 30000 };
}

function _detach(argv, label) {
    return { kind: "detach", argv: argv, label: label };
}

// Packs (M4 on Noctalia) are data: an argv array plus an optional `terminal`
// flag. A pack command can never be a shell string.
function packPlan(command) {
    if (!command || !command.argv || command.argv.length === 0) {
        return { kind: "unsupported", message: "Command is not runnable" };
    }
    if (command.terminal) {
        var parts = [];
        for (var i = 0; i < command.argv.length; i++) {
            parts.push(Context.shellQuote(command.argv[i]));
        }
        return { kind: "terminal", command: parts.join(" "), argv: command.argv, label: "Launched in terminal" };
    }
    return _exec(command.argv, command.timeout || 30000);
}

// What an action id would do against a frozen snapshot.
function plan(actionId, snap) {
    var def = Actions.get(actionId);
    if (!def) return unsupported(actionId);

    var file = _field(snap, "file");
    var project = _field(snap, "project");
    var url = _field(snap, "url");

    if (actionId === "file.copy-path") {
        return file ? { kind: "copy", text: file, label: "Copied: " + file } : missing("file");
    }
    if (actionId === "file.open") {
        return file ? _detach(["xdg-open", file], "Opening file") : missing("file");
    }
    if (actionId === "file.reveal") {
        var dir = file ? Context.dirname(file) : null;
        return dir ? _detach(["xdg-open", dir], "Opening folder") : missing("file");
    }
    if (actionId === "project.copy-path") {
        return project
            ? { kind: "copy", text: project, label: "Copied: " + project }
            : missing("project");
    }
    if (actionId === "git.status") {
        return project
            ? _exec(["git", "-C", project, "status", "--short", "--branch"], 8000)
            : missing("project");
    }
    if (actionId === "git.open-remote") {
        return project
            ? {
                kind: "remote",
                project: project,
                argv: ["git", "-C", project, "remote", "get-url", "origin"],
                timeout: 4000,
            }
            : missing("project");
    }
    if (actionId === "git.push") {
        return project
            ? _exec(["git", "-C", project, "push"], 60000)
            : missing("project");
    }
    if (actionId === "url.open") {
        return url ? _detach(["xdg-open", url], "Opening URL") : missing("url");
    }
    if (actionId === "url.copy") {
        return url ? { kind: "copy", text: url, label: "Copied: " + url } : missing("url");
    }
    if (actionId === "terminal.open-project") {
        if (!project) return missing("project");
        return {
            kind: "terminal",
            command: "cd " + Context.shellQuote(project) + " && exec ${SHELL:-bash}",
            argv: null,
            label: "Opened terminal here",
        };
    }
    if (actionId === "terminal.open") {
        return { kind: "terminal", command: "exec ${SHELL:-bash}", argv: null, label: "Opened terminal" };
    }
    if (actionId === "inbox.capture") {
        return { kind: "inbox" };
    }
    if (actionId === "agent.explain" || actionId === "agent.send") {
        // Task Handoff: the payload is built from the declared snapshot fields
        // and copied for the user's own agent. Provider dispatch is a separate
        // task and is never faked here.
        return { kind: "handoff", intent: actionId === "agent.explain" ? "explain" : "review" };
    }
    if (def.pack && def.command) {
        return packPlan(def.command);
    }
    return unsupported(actionId);
}

// What one workflow step would do. Same shapes as plan(), so the service has a
// single execution path for actions and steps.
function stepPlan(step, snap) {
    if (!step) return { kind: "unsupported", message: "Unknown workflow step" };
    if (step.kind === "command") return packPlan(step.command);
    if (step.kind === "inbox-capture") return { kind: "inbox" };

    var project = _field(snap, "project");
    if (!project) return missing("project");

    if (step.kind === "git-status") {
        return _exec(["git", "-C", project, "status", "--short", "--branch"], 8000);
    }
    if (step.kind === "git-diff-stat") {
        return _exec(["git", "-C", project, "diff", "--stat"], 8000);
    }
    if (step.kind === "git-diff") {
        return _exec(["git", "-C", project, "diff"], 12000);
    }
    return { kind: "unsupported", message: "Unknown workflow step" };
}

// One shape for "run this and show me the lines", so every caller reports the
// same three states: ok with output, ok without output, and failure.
function outputLines(plan, exitCode, stdout, stderr) {
    var lines = Context.splitLines(stdout);
    var errors = Context.splitLines(stderr);

    if (exitCode !== 0) {
        // Never claim a clean tree when git itself failed.
        return {
            ok: false,
            lines: errors.length > 0 ? errors : ["Command failed (exit " + String(exitCode) + ")"],
        };
    }

    for (var i = 0; i < errors.length; i++) lines.push(errors[i]);

    if (lines.length === 0) {
        return { ok: true, lines: [emptyLine(plan)] };
    }
    if (plan && plan.kind === "exec" && isDiff(plan.argv) && lines.length > MAX_DIFF_LINES) {
        var capped = lines.slice(0, MAX_DIFF_LINES);
        capped.push("... " + String(lines.length - MAX_DIFF_LINES) + " more lines");
        return { ok: true, lines: capped };
    }
    return { ok: true, lines: lines };
}

// Empty output is a result, not an error: say what "nothing" means here.
function emptyLine(plan) {
    var argv = (plan && plan.argv) || [];
    if (argv.indexOf("status") !== -1) return "Working tree clean";
    if (argv.indexOf("diff") !== -1) return "No unstaged changes";
    if (argv.indexOf("push") !== -1) return "Nothing to push";
    if (argv.indexOf("get-url") !== -1) return "No origin remote in this project";
    return "Command finished";
}

function isDiff(argv) {
    for (var i = 0; i < (argv || []).length; i++) {
        if (argv[i] === "diff") return true;
    }
    return false;
}