import QtQuick
import QtTest
import "../contextual-launcher/js/context.js" as Context
import "../contextual-launcher/js/actions.js" as Actions
import "../contextual-launcher/js/score.js" as Score
import "../contextual-launcher/js/search.js" as Search
import "../contextual-launcher/js/intent.js" as Intent
import "../contextual-launcher/js/memory.js" as Memory
import "../contextual-launcher/js/history.js" as History
import "../contextual-launcher/js/inbox.js" as Inbox
import "../contextual-launcher/js/workflow.js" as Workflow
import "../contextual-launcher/js/store.js" as Store

// Headless pure-logic harness for Contextual Launcher (Omarchy).
//
// Run from the repository root:
//   tests/run.sh                      (or: qmltestrunner -input tests)
//
// It runs the same Qt JavaScript engine the plugin uses, so the modules under
// test are the real ones: nothing here mocks the logic layer. Only the host
// surface (compositor, process spawn, files) is out of scope by design - those
// live in service.qml and need a live Quickshell host.

TestCase {
    name: "ContextualLauncherLogic"

    // ---- helpers -----------------------------------------------------------

    function fld(value, state, reason) {
        return {
            value: value,
            source: "test",
            confidenceState: state || "verified",
            reason: reason || null,
        };
    }

    function snapshot(overrides, windowClass) {
        var fields = Context.emptyFields();
        var keys = Object.keys(overrides || {});
        for (var i = 0; i < keys.length; i++) fields[keys[i]] = overrides[keys[i]];
        return {
            id: "snap-1",
            takenAt: 1000,
            locked: false,
            fields: fields,
            derived: Context.deriveFlags(windowClass || null),
        };
    }

    function projectSnapshot() {
        return snapshot({
            application: fld("VS Code"),
            "class": fld("code"),
            title: fld("ModernByte - code"),
            project: fld("/home/me/DEV/ModernByte"),
        }, "code");
    }

    function ids(cands) {
        var out = [];
        for (var i = 0; i < cands.length; i++) out.push(cands[i].actionId);
        return out;
    }

    function find(cands, actionId) {
        for (var i = 0; i < cands.length; i++) {
            if (cands[i].actionId === actionId) return cands[i];
        }
        return null;
    }

    function contains(list, value) {
        for (var i = 0; i < (list || []).length; i++) {
            if (list[i] === value) return true;
        }
        return false;
    }

    function join(list) {
        return (list || []).join("\n");
    }

    // ---- context -----------------------------------------------------------

    function test_available_requires_value_and_confidence() {
        verify(Context.available(fld("x")), "a verified value is usable");
        verify(!Context.available(fld(null)), "null is not context");
        verify(!Context.available(fld("")), "empty string is not context");
        // "verified empty" is still no context: an extractor that failed must
        // never be promoted to context.
        verify(!Context.available(fld("x", "unavailable")),
               "an unavailable field is never usable");
        verify(!Context.available(null), "a missing field is not usable");
    }

    function test_empty_snapshot_has_no_context() {
        var empty = snapshot({});
        compare(empty.fields.selection.confidenceState, "unavailable");
        compare(empty.fields.clipboardText.confidenceState, "unavailable");
        verify(!Context.hasContext(empty), "an empty snapshot has no context");
        verify(Context.hasContext(projectSnapshot()), "a project is context");
    }

    function test_parse_title() {
        var r = Context.parseTitle("AuthService.cs — ModernByte — Visual Studio Code");
        compare(r.project, "ModernByte");
        compare(r.file, "AuthService.cs");

        r = Context.parseTitle("main.luau - myproj");
        compare(r.project, "myproj");
        compare(r.file, "main.luau");

        r = Context.parseTitle("/home/me/src/app/index.ts");
        compare(r.project, "app");
        compare(r.file, "/home/me/src/app/index.ts");

        // A release-notes tab: the version is not a file, the project is last.
        r = Context.parseTitle("Release Notes: 1.148.0 - noctalia - Visual Studio Code");
        compare(r.project, "noctalia");
        compare(r.file, null);

        r = Context.parseTitle("");
        compare(r.project, null);
        compare(r.file, null);
    }

    function test_terminal_title_directories() {
        compare(Context.parseTitleDir("~/DEV/app - fish"), "~/DEV/app");
        compare(Context.parseTitleDir("user@host: /srv/app"), "/srv/app");
        compare(Context.parseTitleDir("Ghostty"), null);
        compare(Context.parseTitleDir(null), null);
        // Prose with a slash is not a path.
        compare(Context.parseTitleDir("PR / review needed"), null);
    }

    function test_header_carries_weakest_confidence() {
        var snap = snapshot({
            application: fld("VS Code"),
            "class": fld("code"),
            project: fld("/home/me/src/ModernByte", "verified", "git"),
            file: fld("/home/me/src/ModernByte/src/AuthService.cs", "inferred", "window title"),
        }, "code");
        var head = Context.header(snap);
        compare(head.text, "VS Code · AuthService.cs · ModernByte");
        compare(head.confidenceState, "inferred");
        compare(head.reason, "window title");

        var empty = Context.header(snapshot({}));
        compare(empty.text, "No project context");
        compare(empty.confidenceState, "unavailable");
    }

    function test_remotes_and_urls() {
        compare(Context.normalizeRemote("git@github.com:ModernByte/contextual-launcher.git"),
                "https://github.com/ModernByte/contextual-launcher");
        compare(Context.normalizeRemote("https://gitlab.com/a/b.git"),
                "https://gitlab.com/a/b");
        compare(Context.normalizeRemote("not a remote"), null);
        verify(Context.isUrl("https://noctalia.dev/x"));
        verify(!Context.isUrl("noctalia.dev"));
    }

    // ---- registry and risk -------------------------------------------------

    function test_registry_is_canonical() {
        var defs = Actions.defs();
        compare(defs.length, 18, "the canonical registry minus the M4 packs command");
        var seen = {};
        for (var i = 0; i < defs.length; i++) {
            var def = defs[i];
            verify(def.id !== undefined && def.id !== "", "every action has an id");
            verify(seen[def.id] !== true, "duplicate action id: " + def.id);
            seen[def.id] = true;
            verify(def.riskLevel === "safe" || def.riskLevel === "local"
                   || def.riskLevel === "modify" || def.riskLevel === "external"
                   || def.riskLevel === "critical",
                   "risk level is mandatory: " + def.id);
            verify(def.requiredContext !== undefined, "requiredContext is declared: " + def.id);
            verify(def.aliases !== undefined, "aliases are declared: " + def.id);
        }
        // The port must not invent actions: branch creation is not in the spec.
        compare(Actions.get("git.branch"), null);
        verify(Actions.get("git.push") !== null);
        verify(Actions.get("terminal.open-project") !== null);
        verify(Actions.get("file.reveal") !== null);
    }

    function test_risk_policy() {
        verify(Actions.needsPreview(Actions.get("git.push"), false), "external previews");
        verify(Actions.needsPreview(Actions.get("inbox.capture"), false), "modify previews");
        verify(!Actions.needsPreview(Actions.get("file.open"), false), "local runs directly");
        verify(!Actions.needsPreview(Actions.get("terminal.open"), false), "safe runs directly");
        verify(Actions.needsPreview(Actions.get("terminal.open"), true),
               "Ctrl+Return forces a preview even for safe actions");
    }

    function test_preview_declares_included_and_excluded() {
        var snap = projectSnapshot();
        snap.fields.clipboardText = fld("super-secret");

        var push = Actions.preview(Actions.get("git.push"), snap);
        compare(push.riskLevel, "external");
        compare(push.confirmLabel, "Push");
        verify(contains(push.included, "project path"));
        verify(contains(push.excluded, "credentials"));
        verify(join(push.lines).indexOf("super-secret") === -1,
               "the push preview never shows clipboard text");

        var capture = Actions.preview(Actions.get("inbox.capture"), snap);
        compare(capture.riskLevel, "modify");
        verify(contains(capture.included, "application"));
        verify(contains(capture.excluded, "clipboard text"));
        verify(contains(capture.excluded, "selection"));

        var handoff = Actions.preview(Actions.get("agent.explain"), snap);
        verify(join(handoff.lines).indexOf("super-secret") === -1,
               "the agent preview never includes clipboard text");
        verify(contains(handoff.excluded, "credentials"));
    }

    function test_handoff_is_a_declared_payload() {
        var snap = snapshot({
            application: fld("VS Code"),
            "class": fld("code"),
            title: fld("ModernByte - code"),
            project: fld("/home/me/DEV/ModernByte"),
            file: fld("/home/me/DEV/ModernByte/lib/app.js"),
            url: fld("https://example.com/x"),
            workspace: fld("dev"),
            clipboardText: fld("do-not-send"),
        }, "code");

        var payload = Actions.handoff(Actions.get("agent.explain"), snap);
        verify(payload.text.indexOf("do-not-send") === -1, "clipboard text never leaves");
        verify(payload.text.indexOf("Intent: explain") !== -1);
        verify(payload.text.indexOf("Constraints:") !== -1);
        verify(contains(payload.included, "file"));
        verify(!contains(payload.included, "clipboardText"));
        verify(!contains(payload.included, "selection"));

        var review = Actions.handoff(Actions.get("agent.send"), snap);
        verify(review.text.indexOf("Intent: review") !== -1);
    }

    // ---- ranking -----------------------------------------------------------

    function test_ranking_and_quick_rules() {
        var snap = projectSnapshot();
        var cands = Score.candidates(snap, {});
        verify(cands.length > 0, "a project snapshot yields candidates");
        verify(contains(ids(cands), "workflow.review-changes"),
               "workflows are candidates in Command Mode");

        var list = Score.quick(cands, 5);
        verify(list.length <= 5, "Quick Mode is capped at five rows");
        for (var i = 0; i < list.length; i++) {
            compare(list[i].kind, "action", "Quick Mode never lists workflows");
            verify(list[i].category !== "memory", "maintenance commands stay search-only");
            verify(list[i].contextConfidence !== "unavailable",
                   "Quick Mode only lists candidates with usable context");
        }

        // Universal commands keep working with no context at all (invariant 10).
        var bare = Score.quick(Score.candidates(snapshot({}), {}), 5);
        verify(contains(ids(bare), "terminal.open"), "universal commands survive");
        verify(contains(ids(bare), "context.refresh"), "context commands survive");
    }

    function test_inferred_context_scores_lower() {
        var verified = Score.candidates(projectSnapshot(), {});
        var inferredSnap = projectSnapshot();
        inferredSnap.fields.project = fld("/home/me/DEV/ModernByte", "inferred", "window title");
        var inferred = Score.candidates(inferredSnap, {});

        var a = find(verified, "git.status");
        var b = find(inferred, "git.status");
        verify(a !== null && b !== null, "git.status is a candidate in a project");
        compare(a.score - b.score, 10, "inferred context is penalised by 10");
    }

    function test_pins_are_stable_under_memory() {
        var snap = snapshot({
            application: fld("VS Code"),
            "class": fld("code"),
            project: fld("/home/me/DEV/ModernByte"),
            file: fld("/home/me/DEV/ModernByte/lib/app.js"),
        }, "code");
        var pins = { "git.status": 2, "file.open": 1 };
        var cands = Score.candidates(snap, pins);

        compare(cands[0].actionId, "file.open");
        compare(cands[0].stableShortcut, "Ctrl+1");
        compare(cands[1].actionId, "git.status");
        compare(cands[1].stableShortcut, "Ctrl+2");

        // Action Memory must not move pinned shortcuts or their order.
        var memory = Memory.empty();
        for (var i = 0; i < 20; i++) {
            memory = Memory.record(memory, snap, "terminal.open", 2000 + i);
        }
        var withMemory = Score.candidates(snap, pins, memory);
        compare(withMemory[0].actionId, "file.open");
        compare(withMemory[0].stableShortcut, "Ctrl+1");
        compare(withMemory[1].actionId, "git.status");
        verify(find(withMemory, "terminal.open").score > find(cands, "terminal.open").score,
               "memory nudges an unpinned action up");
    }

    // ---- action memory -----------------------------------------------------

    function test_memory_is_scoped_and_bounded() {
        var snap = projectSnapshot();
        var memory = Memory.empty();
        for (var i = 0; i < 60; i++) memory = Memory.record(memory, snap, "git.status", 1000 + i);

        // One record touches both scopes (app: and project:), so the summed
        // count is twice the number of runs - the bonus stays capped.
        compare(Memory.count(memory, snap, "git.status"), 120);
        compare(Memory.bonus(memory, snap, "git.status"), Memory.MAX_BONUS,
                "the bonus is capped far below a pin");
        compare(Memory.size(memory), 2, "one app scope and one project scope");

        // Another application does not inherit what was learned here.
        var other = snapshot({ application: fld("Firefox"), "class": fld("firefox") }, "firefox");
        compare(Memory.bonus(memory, other, "git.status"), 0);

        compare(Memory.trackable("git.status"), true);
        compare(Memory.trackable("context.lock"), false);
        compare(Memory.trackable("memory.reset"), false);

        compare(Object.keys(Memory.sanitize({ scopes: "garbage" }).scopes).length, 0);
        compare(Object.keys(Memory.sanitize(null).scopes).length, 0);
    }

    // ---- history / inbox ---------------------------------------------------

    function test_history_is_situations_not_a_log() {
        var snap = projectSnapshot();
        snap.fields.clipboardText = fld("secret");
        snap.fields.selection = fld("selection text");

        var record = History.record(snap);
        compare(record.key, "/home/me/DEV/ModernByte");
        verify(record.snapshot.locked, "a stored situation is frozen");
        compare(record.snapshot.fields.clipboardText.confidenceState, "unavailable");
        compare(record.snapshot.fields.selection.confidenceState, "unavailable");

        var list = [];
        for (var i = 0; i < 5; i++) list = History.push(list, History.record(snap), 3);
        compare(list.length, 1, "re-summoning the same situation does not duplicate it");

        var other = History.record(snapshot({
            application: fld("VS Code"),
            "class": fld("code"),
            project: fld("/home/me/DEV/other"),
        }, "code"));
        list = History.push(list, other, 2);
        compare(list.length, 2);
        compare(list[0].key, "/home/me/DEV/other");

        var diff = History.diff(other, record);
        verify(diff !== null, "a different project produces a diff");
        verify(contains(diff.changes, "project: other → ModernByte"));

        compare(History.diff(record, record), null, "nothing to diff otherwise");
    }

    function test_inbox_capture_records_declared_fields_only() {
        var snap = projectSnapshot();
        snap.fields.clipboardText = fld("secret");
        var captured = Inbox.item(snap);

        verify(captured.id.indexOf("inbox-") === 0);
        verify(captured.project === "/home/me/DEV/ModernByte");
        verify(captured.clipboardText === undefined, "no clipboard in an inbox item");
        verify(captured.selection === undefined, "no selection in an inbox item");
        compare(Inbox.label(captured), "ModernByte");

        var list = [];
        for (var i = 0; i < 60; i++) list = Inbox.push(list, Inbox.item(snap), Inbox.MAX_ITEMS);
        compare(list.length, Inbox.MAX_ITEMS, "the inbox is bounded");

        var removed = Inbox.remove(list, list[0].id);
        compare(removed.length, Inbox.MAX_ITEMS - 1);
        compare(Inbox.find(removed, list[0].id), null);

        compare(Inbox.sanitize("garbage").length, 0);
        compare(Inbox.sanitize([{ id: "a" }, null, { nope: 1 }]).length, 1);
    }

    // ---- intent and search -------------------------------------------------

    function test_intent_resolution() {
        var resolved = Intent.resolve("review my changes");
        compare(resolved.actionId, "workflow.review-changes");

        compare(Intent.resolve("review"), null, "a single token is not an intent");
        compare(Intent.resolve("save review changes"), null,
                "two disagreeing intents boost nothing");

        var cands = Score.candidates(projectSnapshot(), {});
        var boost = Intent.boostFor("review my changes", cands);
        verify(boost !== null && boost["workflow.review-changes"] === Intent.BOOST);

        var bare = Score.candidates(snapshot({}), {});
        compare(Intent.boostFor("review my changes", bare), null,
                "an intent never resurrects an unavailable action");
    }

    function test_search_keeps_the_user_in_control() {
        var cands = Score.candidates(projectSnapshot(), {});
        compare(Search.filter(cands, "").length, cands.length);

        // An exact alias (4000) beats an intent boost (2500).
        var intent = Intent.boostFor("review my changes", cands);
        var filtered = Search.filter(cands, "review", intent);
        verify(filtered.length > 0);
        compare(filtered[0].actionId, "workflow.review-changes",
                "the exact alias still wins");

        // Pinned rows stay first among the matches: a pin never makes a row
        // match a query it has no relation to.
        var pinned = Score.candidates(projectSnapshot(), { "git.status": 1 });
        var pinnedFiltered = Search.filter(pinned, "git");
        compare(pinnedFiltered[0].actionId, "git.status");
        compare(pinnedFiltered[0].pinned, true, "a pinned row leads the filtered list");

        // Fuzzy matching is deterministic and subsequence-based.
        verify(Search.fuzzyScore("gst", "git status") !== null);
        compare(Search.fuzzyScore("zzz", "git status"), null);
    }

    // ---- workflows ---------------------------------------------------------

    function test_workflow_risk_is_the_max_of_its_steps() {
        var review = Workflow.get("workflow.review-changes");
        compare(review.riskLevel, "local", "all-local steps stay local");
        compare(review.stepCount, 3);

        var capture = Workflow.get("workflow.capture-review");
        compare(capture.riskLevel, "modify", "one modify step raises the whole run");

        var run = Workflow.newRun(capture, "snap-1", "run-1");
        compare(run.steps.length, 2);
        compare(Workflow.current(run).id, "status");
        compare(Workflow.isRiskGated(Workflow.current(run)), false,
                "the first step is local and runs without confirmation");
        run.stepIndex = 1;
        compare(Workflow.isRiskGated(Workflow.current(run)), true,
                "the capture step must stop for confirmation");
    }

    function test_packs_cannot_shadow_core() {
        var packed = {
            id: "pack.qa.hello",
            label: "QA hello",
            description: "pack action",
            riskLevel: "modify",
            requiredContext: [],
            aliases: [],
            priority: 1,
            pack: "qa",
            packName: "QA Pack",
            command: { argv: ["echo", "hi"] },
        };
        var clash = {
            id: "git.status",
            label: "Hijacked",
            riskLevel: "safe",
            requiredContext: [],
            aliases: [],
            priority: 999,
        };

        var added = Actions.registerPacks([packed, clash]);
        compare(added, 1, "a pack cannot replace a core action");
        compare(Actions.get("git.status").label, "Git status");
        verify(Actions.get("pack.qa.hello") !== null);
        compare(Actions.reason(Actions.get("pack.qa.hello"), snapshot({})),
                "From pack: QA Pack");

        var wfPack = {
            id: "pack.qa.wf",
            label: "QA workflow",
            description: "two steps",
            requiredContext: [],
            priority: 1,
            steps: [
                { id: "a", label: "one", riskLevel: "local", kind: "command",
                  command: { argv: ["true"] } },
                { id: "b", label: "two", riskLevel: "external", kind: "command",
                  command: { argv: ["true"] } },
            ],
        };
        compare(Workflow.registerPacks([wfPack]), 1);
        compare(Workflow.get("pack.qa.wf").riskLevel, "external",
                "the workflow risk is computed, never declared by the pack");

        // Leave the registry as the plugin ships it.
        Actions.registerPacks([]);
        Workflow.registerPacks([]);
    }

    // ---- persistence codec -------------------------------------------------

    function test_store_codec_is_corruption_safe() {
        compare(Store.parse("{not json", "fallback"), "fallback");
        compare(Store.parse("", "fallback"), "fallback");
        compare(Store.parse(null, "fallback"), "fallback");
        compare(Store.parse("{\"a\":1}", {}).a, 1);
        compare(Store.stringify({ a: 1 }), "{\"a\":1}");

        var pins = Store.sanitizePins({ "git.status": 2, "file.open": 2, "url.copy": 9, "x": "nope" });
        compare(Object.keys(pins).length, 1, "duplicate and out-of-range slots are dropped");
        compare(pins["git.status"], 2);

        var locked = Store.sanitizeLocked({
            snapshot: {
                id: "snap-1",
                fields: {
                    project: fld("/home/me/DEV/ModernByte"),
                    clipboardText: fld("secret"),
                    selection: fld("selected"),
                },
            },
        });
        compare(locked.snapshot.fields.clipboardText.confidenceState, "unavailable");
        compare(locked.snapshot.fields.selection.confidenceState, "unavailable");
        verify(locked.snapshot.locked);
        compare(Store.sanitizeLocked({}), null);

        var history = [];
        for (var i = 0; i < 5; i++) {
            history.push({
                id: "snap-" + i,
                takenAt: i,
                snapshot: {
                    id: "snap-" + i,
                    fields: { clipboardText: fld("secret"), selection: fld("selected") },
                },
            });
        }
        var trimmed = Store.sanitizeHistory(history, 2);
        compare(trimmed.length, 2, "history is bounded on load");
        compare(trimmed[0].snapshot.fields.clipboardText.confidenceState, "unavailable");

        compare(Store.sanitizeKey("locked", "garbage"), null);
        compare(Store.sanitizeKey("inbox", "garbage").length, 0);
    }
}