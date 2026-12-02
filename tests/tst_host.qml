import QtQuick
import QtTest

import "../contextual-launcher/js/pool.js" as Pool
import "../contextual-launcher/js/enrich.js" as Enrich
import "../contextual-launcher/js/context.js" as Context

// Headless harness for the host-facing halves of the Omarchy port.
//
// The Quickshell adapter itself cannot run here (no Quickshell, no Hyprland), so
// it is deliberately split in three: `js/pool.js` (slot accounting),
// `js/enrich.js` (the extraction flow) and the thin I/O file. This suite covers
// the first two against a table-driven fake `exec`, which is exactly the shape
// the adapter has to provide: argv in, (exitCode, stdout, stderr) out.
//
// Run: tests/run.sh (or: qmltestrunner -input tests)

TestCase {
    id: testCase
    name: "ContextualLauncherHost"

    // ---- fake host ---------------------------------------------------------

    property var calls: []
    property var answers: ({})
    property bool allTimeouts: false

    function init() {
        testCase.calls = []
        testCase.answers = ({})
        testCase.allTimeouts = false
        Enrich.reset()
    }

    function answer(argv, code, stdout, stderr) {
        testCase.answers[argv.join(" ")] = {
            code: code,
            stdout: stdout === undefined ? "" : stdout,
            stderr: stderr === undefined ? "" : stderr,
        }
    }

    // The primitive `js/enrich.js` is written against. A command that was not
    // declared fails, which is how a real host answers an unknown cwd or a
    // directory that is not a repository.
    function fakeExec(argv, timeout, callback) {
        testCase.calls.push({ argv: argv, timeout: timeout })

        if (testCase.allTimeouts) {
            callback(-1, "", "timed out")
            return
        }

        let reply = testCase.answers[argv.join(" ")]
        if (reply === undefined) {
            callback(1, "", "not in the table")
            return
        }
        callback(reply.code, reply.stdout, reply.stderr)
    }

    function callsStartingWith(prefix) {
        let n = 0
        for (let i = 0; i < testCase.calls.length; i++) {
            if (testCase.calls[i].argv.join(" ").indexOf(prefix) === 0) n += 1
        }
        return n
    }

    function contextFields(windowClass, title, pid) {
        let fields = Context.emptyFields()
        fields.application = Context.field(windowClass === null ? "" : windowClass,
                                           "compositor", "verified")
        fields["class"] = windowClass === null
            ? Context.unavailable("no window class")
            : Context.field(windowClass, "compositor", "verified")
        fields.title = title === null
            ? Context.unavailable("no window title")
            : Context.field(title, "compositor", "verified")
        fields.pid = pid === null || pid === undefined
            ? Context.unavailable("no process id")
            : Context.field(String(pid), "compositor", "verified")
        return fields
    }

    function enrichOnce(fields) {
        let doneCount = 0
        Enrich.enrich(fields, testCase.fakeExec, function () { doneCount += 1 })
        return doneCount
    }

    // ---- pool: slots and the queue ----------------------------------------

    function test_pool_starts_up_to_the_limit_and_queues_the_rest() {
        let state = Pool.create()
        compare(Pool.limitOf(state), 4, "the default pool is four processes")

        let started = 0
        for (let i = 0; i < 5; i++) {
            if (Pool.submit(state, { key: "k", timeout: 100 }).start) started += 1
        }

        compare(started, 4)
        compare(Pool.active(state).length, 4, "never more than the limit")
        compare(Pool.pending(state).length, 1)
    }

    function test_pool_finish_promotes_the_oldest_request() {
        let state = Pool.create(2)
        let a = Pool.submit(state, { key: "a", timeout: 0 })
        let b = Pool.submit(state, { key: "b", timeout: 0 })
        let c = Pool.submit(state, { key: "c", timeout: 0 })
        let d = Pool.submit(state, { key: "d", timeout: 0 })

        compare(a.start, true)
        compare(b.start, true)
        compare(c.start, false)
        compare(d.start, false)
        compare(Pool.pending(state).join(","), c.id + "," + d.id, "the queue is FIFO")

        let released = Pool.finish(state, a.id)
        compare(released.start.key, "c", "the oldest queued request is handed over")
        compare(released.id, c.id, "with its id, so the adapter can find its argv")
        compare(Pool.active(state).join(","), b.id + "," + c.id)
        compare(Pool.pending(state).join(","), d.id)

        compare(Pool.finish(state, "not-a-request").start, null,
                "an unknown id never promotes twice")
    }

    function test_pool_expire_frees_the_slot_and_keeps_the_limit() {
        let state = Pool.create(1)
        let a = Pool.submit(state, { key: "a", timeout: 10 })
        let b = Pool.submit(state, { key: "b", timeout: 10 })

        compare(Pool.active(state).length, 1)
        compare(Pool.pending(state).length, 1)

        let released = Pool.expire(state, a.id)
        compare(released.start.key, "b", "a timed-out request still frees its slot")
        compare(Pool.active(state).join(","), b.id)

        let c = Pool.submit(state, { key: "c", timeout: 10 })
        compare(c.start, false, "and the limit is still one")
        compare(Pool.pending(state).length, 1)
    }

    function test_pool_cancel_key_drops_active_and_queued_requests() {
        let state = Pool.create(2)
        let a = Pool.submit(state, { key: "old", timeout: 0 })
        let b = Pool.submit(state, { key: "keep", timeout: 0 })
        let c = Pool.submit(state, { key: "old", timeout: 0 })
        let d = Pool.submit(state, { key: "keep", timeout: 0 })

        compare(a.start, true)
        compare(b.start, true)
        compare(c.start, false, "the second old request is queued")
        compare(d.start, false)

        let dropped = Pool.cancelKey(state, "old")
        compare(dropped.cancelled.length, 2, "both the running and the queued one")

        let sawActive = false
        let sawQueued = false
        for (let i = 0; i < dropped.cancelled.length; i++) {
            if (dropped.cancelled[i].id === a.id) sawActive = dropped.cancelled[i].active === true
            if (dropped.cancelled[i].id === c.id) sawQueued = dropped.cancelled[i].active === false
        }
        verify(sawActive, "the running request is reported as active")
        verify(sawQueued, "the queued request is reported as pending")

        compare(dropped.started.length, 1, "the freed slot is filled from the queue")
        compare(dropped.started[0].id, d.id)

        compare(Pool.active(state).join(","), b.id + "," + d.id)
        compare(Pool.pending(state).length, 0, "nothing stale is left waiting")

        // A superseded group must not keep a slot: both remaining slots are the
        // ones the other key already held.
        compare(Pool.cancelKey(state, "old").cancelled.length, 0)
    }

    // ---- enrich: terminals -------------------------------------------------

    function test_terminal_with_a_title_directory_resolves_the_git_root() {
        answer(["printenv", "HOME"], 0, "/home/me\n")
        answer(["git", "-C", "/home/me/DEV/app", "rev-parse", "--show-toplevel"], 0,
               "/home/me/DEV/app\n")

        let fields = contextFields("com.mitchellh.ghostty", "~/DEV/app — fish", 4242)
        compare(enrichOnce(fields), 1, "done is called exactly once")

        compare(fields.project.value, "/home/me/DEV/app")
        compare(fields.project.confidenceState, "verified")
        compare(fields.project.reason, "terminal title + git")
        compare(fields.file.confidenceState, "unavailable", "a terminal has no file")
        compare(callsStartingWith("ps"), 0, "the title was enough; the tree was not read")
    }

    function test_terminal_without_a_title_directory_walks_the_process_tree() {
        answer(["ps", "-eo", "pid=,ppid="], 0,
               "  100     1\n  200   100\n  300   200\n  400   300\n 2000   100\n")
        answer(["readlink", "/proc/200/cwd"], 0, "/tmp\n")
        answer(["readlink", "/proc/2000/cwd"], 0, "/srv/app\n")
        answer(["git", "-C", "/srv/app", "rev-parse", "--show-toplevel"], 0, "/srv/app\n")

        let fields = contextFields("com.mitchellh.ghostty", "fish", 100)
        compare(enrichOnce(fields), 1)

        compare(fields.project.value, "/srv/app",
                "the first descendant whose cwd is a repository wins")
        compare(fields.project.reason, "shell cwd + git")
        compare(callsStartingWith("readlink /proc/200/"), 1)
        verify(callsStartingWith("readlink /proc/2000/") === 1, "the tree is walked in order")
        verify(callsStartingWith("readlink /proc/300/") === 0,
               "the walk stops at the first answer")
    }

    function test_terminal_falls_back_to_the_emulator_cwd() {
        answer(["ps", "-eo", "pid=,ppid="], 0, "  100     1\n")
        answer(["readlink", "/proc/100/cwd"], 0, "/srv/emulator\n")
        answer(["git", "-C", "/srv/emulator", "rev-parse", "--show-toplevel"], 0,
               "/srv/emulator\n")

        let fields = contextFields("com.mitchellh.ghostty", "fish", 100)
        compare(enrichOnce(fields), 1)

        compare(fields.project.value, "/srv/emulator")
        compare(fields.project.reason, "process cwd + git")
    }

    // ---- enrich: editors ---------------------------------------------------

    function test_editor_with_an_absolute_path_in_the_title() {
        answer(["git", "-C", "/home/me/DEV/app/lib", "rev-parse", "--show-toplevel"], 0,
               "/home/me/DEV/app\n")

        let fields = contextFields("code", "/home/me/DEV/app/lib/app.js - Visual Studio Code", 10)
        compare(enrichOnce(fields), 1)

        compare(fields.file.value, "/home/me/DEV/app/lib/app.js")
        compare(fields.file.confidenceState, "inferred", "a title is a hint, not proof")
        compare(fields.file.reason, "window title")
        compare(fields.project.value, "/home/me/DEV/app")
        compare(fields.project.confidenceState, "verified")
        compare(fields.project.reason, "git root of the file")
    }

    function test_editor_project_name_is_found_under_the_usual_roots() {
        answer(["printenv", "HOME"], 0, "/home/me\n")
        answer(["test", "-d", "/home/me/DEV/ModernByte/.git"], 0)
        answer(["git", "-C", "/home/me/DEV/ModernByte", "ls-files", "--full-name"], 0,
               "lib/app.js\napp.js\ndeep/x/app.js\n")
        answer(["test", "-e", "/home/me/DEV/ModernByte/app.js"], 0)

        let fields = contextFields("code", "app.js - ModernByte - Visual Studio Code", 11)
        compare(enrichOnce(fields), 1)

        compare(fields.project.value, "/home/me/DEV/ModernByte")
        compare(fields.project.reason, "project name + git")
        compare(fields.file.value, "/home/me/DEV/ModernByte/app.js",
                "the shortest tracked match by basename")
        compare(fields.file.confidenceState, "inferred")
        compare(fields.file.reason, "window title + git")

        verify(callsStartingWith("test -d /home/me/DEV/ModernByte/.git") === 1)
        compare(callsStartingWith("test -d /home/me/Projects/ModernByte/.git"), 0,
                "the roots are tried in order and stop at the first hit")
    }

    function test_editor_unknown_project_stays_unavailable() {
        answer(["printenv", "HOME"], 0, "/home/me\n")

        let fields = contextFields("code", "app.js - Nowhere - Visual Studio Code", 12)
        compare(enrichOnce(fields), 1)

        compare(fields.project.confidenceState, "unavailable")
        compare(fields.project.reason, "process cwd unavailable",
                "with a pid the cwd is tried after the roots, and its failure is reported")

        // Without a pid there is nothing left to try, and that is said plainly.
        let orphan = contextFields("code", "app.js - Nowhere - Visual Studio Code", null)
        compare(enrichOnce(orphan), 1)
        compare(orphan.project.reason, "project not found")
        compare(orphan.file.reason, "file path unavailable")
    }

    // ---- enrich: privacy ---------------------------------------------------

    function test_private_application_is_never_inspected() {
        let fields = contextFields("keepassxc", "secrets.kdbx - KeePassXC", 999)
        compare(enrichOnce(fields), 1)

        compare(fields.project.confidenceState, "unavailable")
        compare(fields.project.reason, "app excluded by privacy")
        compare(fields.file.reason, "app excluded by privacy")
        compare(testCase.calls.length, 0, "no process is spawned for a private app")
    }

    // ---- enrich: contracts -------------------------------------------------

    function test_missing_pid_leaves_the_fields_unavailable() {
        let terminal = contextFields("com.mitchellh.ghostty", "fish", null)
        compare(enrichOnce(terminal), 1)
        compare(terminal.project.confidenceState, "unavailable")
        compare(terminal.file.confidenceState, "unavailable")
        compare(testCase.calls.length, 0, "a terminal without a pid cannot be resolved")

        let editor = contextFields("code", "Untitled", null)
        compare(enrichOnce(editor), 1)
        compare(editor.project.confidenceState, "unavailable")
        compare(editor.file.confidenceState, "unavailable")
        compare(testCase.calls.length, 0)
    }

    function test_done_is_called_once_when_every_command_fails() {
        testCase.allTimeouts = true

        let fields = contextFields("com.mitchellh.ghostty", "~/DEV/app — fish", 100)
        compare(enrichOnce(fields), 1, "a timeout is an answer, not an endless chain")
        compare(fields.project.confidenceState, "unavailable")
        compare(fields.project.reason, "process cwd unavailable")
    }

    function test_done_is_called_once_when_git_fails() {
        answer(["git", "-C", "/home/me/DEV/app/lib", "rev-parse", "--show-toplevel"], 128,
               "", "fatal: not a git repository\n")

        let fields = contextFields("code", "/home/me/DEV/app/lib/app.js", 13)
        compare(enrichOnce(fields), 1)

        compare(fields.project.confidenceState, "unavailable")
        compare(fields.project.reason, "not a git repository")
        compare(fields.file.value, "/home/me/DEV/app/lib/app.js",
                "the file from the title is still worth showing")
    }

    function test_the_second_enrich_does_not_ask_again() {
        answer(["printenv", "HOME"], 0, "/home/me\n")
        answer(["test", "-d", "/home/me/DEV/ModernByte/.git"], 0)
        answer(["git", "-C", "/home/me/DEV/ModernByte", "ls-files", "--full-name"], 0,
               "app.js\n")
        answer(["test", "-e", "/home/me/DEV/ModernByte/app.js"], 0)

        let first = contextFields("code", "app.js - ModernByte - Visual Studio Code", 11)
        compare(enrichOnce(first), 1)
        compare(first.project.value, "/home/me/DEV/ModernByte")

        let asked = testCase.calls.length
        verify(asked > 0, "the first pass did ask")

        let second = contextFields("code", "app.js - ModernByte - Visual Studio Code", 11)
        compare(enrichOnce(second), 1)
        compare(second.project.value, "/home/me/DEV/ModernByte")
        compare(second.file.value, "/home/me/DEV/ModernByte/app.js")
        compare(testCase.calls.length, asked, "a cached answer spawns nothing")

        // A different project must not be served from the previous cache.
        answer(["test", "-d", "/home/me/DEV/Other/.git"], 0)
        answer(["git", "-C", "/home/me/DEV/Other", "ls-files", "--full-name"], 0, "main.js\n")
        answer(["test", "-e", "/home/me/DEV/Other/main.js"], 0)
        let third = contextFields("code", "main.js - Other - Visual Studio Code", 11)
        compare(enrichOnce(third), 1)
        compare(third.project.value, "/home/me/DEV/Other")
    }
}