.pragma library

// Contextual Launcher — context extractors (Omarchy / Quickshell port).
//
// Mirrors noctalia/lib/enrich.luau one branch at a time: a terminal is resolved
// through its shell's working directory, an editor through its window title, a
// file through `git ls-files`, and anything unresolved stays `unavailable`.
//
// Everything here is pure: the module never spawns a process and never touches a
// file. It receives `exec(argv, timeout, callback)` from the host adapter, which
// is the only component allowed to run anything, and answers through
// `callback(done)` exactly once.
//
// The adapter is expected to answer a timed-out request with (-1, "", "timed
// out"); this module treats any non-zero exit as "unknown" and never promotes a
// guess to context.

.import "context.js" as Context

// Same budgets as the canonical implementation: a slow git must not hold a slot
// for a summon, and every one of these is a fallback, never a required step.
var CWD_TIMEOUT = 2500;
var GIT_ROOT_TIMEOUT = 3000;
var LS_FILES_TIMEOUT = 5000;
var PS_TIMEOUT = 2000;
var TEST_TIMEOUT = 2000;
var HOME_TIMEOUT = 2000;

// A process tree is walked breadth-first, and only a handful of descendants are
// worth asking: the nearest one is usually the shell, which beats a helper the
// emulator spawned.
var MAX_TREE_CANDIDATES = 10;
var MAX_TREE_DEPTH = 4;

// Where a project name from a window title is looked for. Order matters: the
// first hit wins, and a miss is cached.
var PROJECT_ROOTS = [
    "~/DEV", "~/Projects", "~/projects", "~/src", "~/code",
    "~/Documents", "~/work", "~",
];

// `false` is a cached miss, which is why `hasOwnProperty` is used instead of a
// truthiness test: "I looked and it is not there" must not be re-asked.
var _projectCache = {};
var _fileCache = {};
var _homeDir = null;

// Test hook. In the shell the module lives as long as the shell does; the cache
// is what stops a summon from re-running git every time.
function reset() {
    _projectCache = {};
    _fileCache = {};
    _homeDir = null;
}

// Fills `project`, `file` (and leaves `url` to the caller: no extractor in the
// canonical implementation sets it). `done` is called exactly once, whatever the
// branches below do.
function enrich(fields, exec, done) {
    var finished = false;

    function finishOnce() {
        if (finished) return;
        finished = true;
        if (typeof done === "function") done();
    }

    if (!fields || typeof exec !== "function") {
        finishOnce();
        return;
    }

    var windowClass = Context.available(fields["class"]) ? String(fields["class"].value) : null;
    var title = Context.available(fields.title) ? String(fields.title.value) : null;
    var pid = Context.available(fields.pid) ? _toPid(fields.pid.value) : null;
    var derived = Context.deriveFlags(windowClass);

    // A password manager is context the user did not offer: the window class is
    // enough to know, and nothing is read from the process or the title.
    if (derived.isPrivate) {
        fields.project = Context.unavailable("app excluded by privacy", "extractor");
        fields.file = Context.unavailable("app excluded by privacy", "extractor");
        finishOnce();
        return;
    }

    if (derived.isTerminal && pid !== null) {
        resolveTerminal(exec, pid, title, fields, finishOnce);
        return;
    }

    if (derived.isEditor) {
        var parts = Context.parseTitle(title);
        var projectName = parts.project;
        var fileName = parts.file;

        // A path embedded in the title is the strongest signal an editor gives.
        if (fileName && Context.isAbsolutePath(fileName)) {
            fields.file = Context.field(fileName, "extractor", "inferred", "window title");
            resolveGitRoot(exec, Context.dirname(fileName), function (root) {
                fields.project = root !== null
                    ? Context.field(root, "extractor", "verified", "git root of the file")
                    : Context.unavailable("not a git repository", "extractor");
                finishOnce();
            });
            return;
        }

        if (projectName) {
            resolveProjectByName(exec, projectName, function (root) {
                if (root === null) {
                    // The title named a project that is not where we look. The
                    // editor's own working directory is a stronger signal than
                    // giving up.
                    if (pid !== null) {
                        resolveFromCwd(exec, pid, fileName, fields, finishOnce);
                        return;
                    }
                    fields.project = Context.unavailable("project not found", "extractor");
                    fields.file = Context.unavailable("file path unavailable", "extractor");
                    finishOnce();
                    return;
                }

                fields.project = Context.field(root, "extractor", "verified", "project name + git");
                if (!fileName) {
                    finishOnce();
                    return;
                }

                resolveFileByName(exec, root, fileName, function (path) {
                    fields.file = path
                        ? Context.field(path, "extractor", "inferred", "window title + git")
                        : Context.unavailable("file not found in project", "extractor");
                    finishOnce();
                });
            });
            return;
        }

        // Folder windows and titles without a path: the process cwd is all we
        // have left.
        if (pid !== null) {
            resolveFromCwd(exec, pid, fileName, fields, finishOnce);
            return;
        }
    }

    finishOnce();
}

// ---- extractors ------------------------------------------------------------

// `git -C <dir> rev-parse --show-toplevel` is the only definition of "project"
// this product trusts.
function resolveGitRoot(exec, dir, callback) {
    if (dir === null || dir === undefined || dir === "") {
        callback(null);
        return;
    }

    exec(["git", "-C", String(dir), "rev-parse", "--show-toplevel"], GIT_ROOT_TIMEOUT,
         function (code, stdout) {
        var root = Context.trim(stdout);
        if (Number(code) === 0 && root !== "") callback(root);
        else callback(null);
    });
}

// The canonical implementation had a synchronous `fileExists`; here every probe
// is a process, so `test -d/-e` goes through the same `exec`.
function _probe(exec, flag, path, callback) {
    exec(["test", flag, String(path)], TEST_TIMEOUT, function (code) {
        callback(Number(code) === 0);
    });
}

function _toPid(value) {
    var n = Number(value);
    if (!isFinite(n) || n <= 0) return null;
    return Math.floor(n);
}

// `~` is expanded by a shell, and no request here goes through one: the home
// directory is asked for once and remembered. A missing answer only disables the
// `~/...` roots; absolute paths keep working.
function _home(exec, callback) {
    if (_homeDir !== null) {
        callback(_homeDir === "" ? null : _homeDir);
        return;
    }

    exec(["printenv", "HOME"], HOME_TIMEOUT, function (code, stdout) {
        var dir = Context.trim(stdout);
        if (Number(code) === 0 && dir !== "" && dir.charAt(0) === "/") {
            _homeDir = dir;
            callback(dir);
            return;
        }
        _homeDir = "";
        callback(null);
    });
}

function _expand(exec, path, callback) {
    var value = String(path);
    if (value.slice(0, 2) !== "~/") {
        callback(value);
        return;
    }
    _home(exec, function (home) {
        callback(home === null ? null : home + value.slice(1));
    });
}

// An editor title usually carries "file - project": the project may be an
// absolute path, or a bare name that has to be found under the usual roots.
function resolveProjectByName(exec, name, callback) {
    if (name === null || name === undefined || name === "") {
        callback(null);
        return;
    }

    var key = String(name);
    if (_projectCache.hasOwnProperty(key)) {
        callback(_projectCache[key] === false ? null : _projectCache[key]);
        return;
    }

    if (Context.isAbsolutePath(key)) {
        _expand(exec, key, function (path) {
            if (path === null) {
                _projectCache[key] = false;
                callback(null);
                return;
            }
            _probe(exec, "-d", path + "/.git", function (ok) {
                _projectCache[key] = ok ? path : false;
                callback(ok ? path : null);
            });
        });
        return;
    }

    _nextRoot(exec, key, 0, callback);
}

function _nextRoot(exec, name, index, callback) {
    if (index >= PROJECT_ROOTS.length) {
        _projectCache[name] = false;
        callback(null);
        return;
    }

    _expand(exec, PROJECT_ROOTS[index], function (root) {
        if (root === null) {
            _nextRoot(exec, name, index + 1, callback);
            return;
        }

        var candidate = String(root).replace(/\/+$/, "") + "/" + name;
        _probe(exec, "-d", candidate + "/.git", function (ok) {
            if (ok) {
                _projectCache[name] = candidate;
                callback(candidate);
                return;
            }
            _nextRoot(exec, name, index + 1, callback);
        });
    });
}

// A window title names a file, not a path: the shortest tracked path with that
// basename is the best guess ("app.js" beats "lib/deep/app.js"), and it still has
// to exist on disk before it is published.
function resolveFileByName(exec, root, name, callback) {
    var key = String(root) + "|" + String(name);
    if (_fileCache.hasOwnProperty(key)) {
        callback(_fileCache[key] === false ? null : _fileCache[key]);
        return;
    }

    exec(["git", "-C", String(root), "ls-files", "--full-name"], LS_FILES_TIMEOUT,
         function (code, stdout) {
        if (Number(code) !== 0) {
            _fileCache[key] = false;
            callback(null);
            return;
        }

        var best = null;
        var lines = Context.splitLines(stdout);
        for (var i = 0; i < lines.length; i++) {
            if (Context.basename(lines[i]) !== name) continue;
            if (best === null || lines[i].length < best.length) best = lines[i];
        }

        if (best === null) {
            _fileCache[key] = false;
            callback(null);
            return;
        }

        var path = String(root) + "/" + best;
        _probe(exec, "-e", path, function (ok) {
            _fileCache[key] = ok ? path : false;
            callback(ok ? path : null);
        });
    });
}

// The process working directory: the fallback for editors, and the last resort
// for a terminal whose tree resolved nothing.
function resolveFromCwd(exec, pid, fileName, fields, finishOnce) {
    exec(["readlink", "/proc/" + String(pid) + "/cwd"], CWD_TIMEOUT, function (code, stdout) {
        var dir = Context.trim(stdout);
        if (Number(code) !== 0 || dir === "") {
            fields.project = Context.unavailable("process cwd unavailable", "extractor");
            if (fileName) fields.file = Context.unavailable("file path unavailable", "extractor");
            finishOnce();
            return;
        }

        resolveGitRoot(exec, dir, function (root) {
            if (root === null) {
                fields.project = Context.unavailable("not a git repository", "extractor");
                if (fileName) fields.file = Context.unavailable("file path unavailable", "extractor");
                finishOnce();
                return;
            }

            fields.project = Context.field(root, "extractor", "verified", "process cwd + git");
            if (!fileName) {
                finishOnce();
                return;
            }

            resolveFileByName(exec, root, fileName, function (path) {
                fields.file = path
                    ? Context.field(path, "extractor", "inferred", "window title + git")
                    : Context.unavailable("file not found in project", "extractor");
                finishOnce();
            });
        });
    });
}

// Terminals need a different path than editors. The focused window belongs to
// the emulator, not to the shell: its own cwd is the directory the emulator was
// started in, so a user who `cd`s inside the window leaves the launcher behind.
// The shell's cwd is the real context, and it is found through the process tree.
function listDescendants(exec, rootPid, callback) {
    exec(["ps", "-eo", "pid=,ppid="], PS_TIMEOUT, function (code, stdout) {
        if (Number(code) !== 0) {
            callback([]);
            return;
        }

        var children = {};
        var lines = Context.splitLines(stdout);
        for (var i = 0; i < lines.length; i++) {
            var match = lines[i].match(/^\s*(\d+)\s+(\d+)\s*$/);
            if (!match) continue;
            var parent = String(Number(match[2]));
            if (!children.hasOwnProperty(parent)) children[parent] = [];
            children[parent].push(Number(match[1]));
        }

        var out = [];
        var seen = {};
        var root = Number(rootPid);
        seen[String(root)] = true;
        var queue = [{ pid: root, depth: 0 }];
        var head = 0;

        while (head < queue.length && out.length < MAX_TREE_CANDIDATES) {
            var entry = queue[head];
            head += 1;
            if (entry.depth >= MAX_TREE_DEPTH) continue;

            var kids = children[String(entry.pid)] || [];
            for (var j = 0; j < kids.length; j++) {
                var child = kids[j];
                if (seen[String(child)]) continue;
                seen[String(child)] = true;
                out.push(child);
                queue.push({ pid: child, depth: entry.depth + 1 });
                if (out.length >= MAX_TREE_CANDIDATES) break;
            }
        }

        callback(out);
    });
}

function resolveTerminal(exec, pid, title, fields, finishOnce) {
    function useProject(root, reason) {
        fields.project = Context.field(root, "extractor", "verified", reason);
        finishOnce();
    }

    function fromPids(pids, index) {
        if (index >= pids.length) {
            // Nothing in the tree resolved. The emulator's own cwd is still right
            // when the terminal was started inside a repository.
            resolveFromCwd(exec, pid, null, fields, finishOnce);
            return;
        }

        exec(["readlink", "/proc/" + String(pids[index]) + "/cwd"], CWD_TIMEOUT,
             function (code, stdout) {
            var dir = Context.trim(stdout);
            if (Number(code) !== 0 || dir === "") {
                fromPids(pids, index + 1);
                return;
            }

            resolveGitRoot(exec, dir, function (root) {
                if (root !== null) {
                    useProject(root, "shell cwd + git");
                    return;
                }
                fromPids(pids, index + 1);
            });
        });
    }

    // A title that carries a directory is per-window, which is the only precise
    // signal for single-instance emulators (one process, many windows).
    var titleDir = Context.parseTitleDir(title);
    if (titleDir !== null) {
        _expand(exec, titleDir, function (expanded) {
            if (expanded === null) {
                listDescendants(exec, pid, function (pids) { fromPids(pids, 0); });
                return;
            }
            resolveGitRoot(exec, expanded, function (root) {
                if (root !== null) {
                    useProject(root, "terminal title + git");
                    return;
                }
                listDescendants(exec, pid, function (pids) { fromPids(pids, 0); });
            });
        });
        return;
    }

    listDescendants(exec, pid, function (pids) { fromPids(pids, 0); });
}