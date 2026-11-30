# Contextual Launcher — Product

**Contextual Command Center.** Not another app launcher that happens to know the focused window. A single surface that understands the current working situation and shortens the path from intent to result.

Version: 1.1.1-design  
Applies to: Noctalia 5 and Omarchy 4. Platform mapping lives in each package. Data types are in [DATA-CONTRACTS.md](DATA-CONTRACTS.md).

The user should not have to remember which commands exist. The launcher infers the situation and offers a few actions that are actually useful. It must not become a chatty assistant that guesses thoughts and interrupts work.

---

## 1. Product thesis

1. The user is already in some application.
2. They summon one panel, always the same one.
3. The panel holds a stable snapshot of that situation.
4. It shows a handful of relevant actions, not a catalogue.
5. The action runs without a tour of other apps.

Strength is not the number of commands and not the presence of AI. Strength is a correct context, a short list, and a predictable execution path.

Three features define the product:

| Feature | Job |
|---|---|
| Context Snapshot | Freeze the situation for the whole overlay session |
| Context Bridge | Carry that situation across apps and into an agent |
| Workflow Engine | Run an ordered sequence with progress, cancel, and retry |

Everything else supports those three.

---

## 2. One overlay, three modes

There is one overlay. Not three windows and not three launchers.

| Mode | When | What the user sees |
|---|---|---|
| Quick | Default summon | Context header + 3–5 ranked actions |
| Command | User starts typing, or `Ctrl+K` | Full search across actions, aliases, workflows, universal commands |
| Context | `Tab` | Snapshot details, confidence, related resources, timeline, diff |

Rules:

- A normal summon opens Quick Mode.
- Typing expands into Command Mode without a mode switch ceremony.
- `Tab` moves to Context Mode. `Esc` steps back, then closes.
- The user never has to remember three entry points.

### Hierarchy inside the overlay

1. What is the context right now?
2. What can be done with it?
3. How is the chosen action executed, previewed, or confirmed?
4. How do I go back?

### Visual character

Minimal dark command surface, native to the host shell.

- Compact context header.
- One search field.
- A short action list with a one-line description and a key hint.
- Small icons. No decorative charts in the overlay.
- Motion only to explain state (open, mode change, confirm, progress).
- No glassmorphism showcase, no cyberpunk chrome, no giant cards.

Quick stays small. Command grows the list. Context replaces the list with the snapshot. Same window.

---

## 3. Context Snapshot

On open, the service freezes a snapshot. Actions in this session bind to that snapshot, not to whatever window happens to be focused later.

```
Context Snapshot
├── Application
├── Window title / class
├── Workspace and output
├── Project (git root, name)
├── File
├── URL / domain
├── Selection
└── Clipboard (text by default)
```

Why it exists: the user opens the overlay in an IDE, starts an AI action, then the focus moves to a browser. Without a snapshot the action would silently attach to the wrong file or URL. That is unacceptable for AI, git, and anything destructive.

Rules:

- Snapshot is taken once per overlay session.
- Focus changes while the overlay is open do not mutate it.
- The user can explicitly refresh (`Context Lock` off, or a Refresh action).
- Closing the overlay drops the session snapshot. The next open takes a new one.
- Background collectors may keep updating a live context for the *next* open. They must not rewrite the active snapshot.

### Context Lock

Lock is explicit. It is never inferred.

Rules:

1. Ordinary Snapshot lives only for the current overlay session.
2. Refresh replaces the session Snapshot from live context (or from Lock if still locked).
3. Lock stores the current session Snapshot as a persistent preference.
4. Closing the overlay drops the session Snapshot. A locked preference remains on disk.
5. The next summon uses the locked Snapshot instead of live context until Unlock.
6. Unlock clears the preference; the next Refresh or summon uses live context again.
7. Window switches never mutate a session Snapshot and never mutate a locked preference.
8. If a locked Snapshot points at a missing file or closed project, mark it invalid, show the reason in Context Mode, keep Universal Commands, and offer Unlock / Refresh. Do not silently substitute live context.

```
LOCKED
ModernByte / orbitfm
src/Services/AgentService.cs
```

### Context Confidence

Actions already carry a score. Confidence is a separate, user-facing fact about the *context*, not a percentage.

| State | Meaning | Example |
|---|---|---|
| Verified | Extracted from a reliable source | IDE file via a known integration, git root from `.git` |
| Inferred | Parsed from a weak signal | Path guessed from a window title, URL seen only on the clipboard |
| Unavailable | Field missing | No project, no selection |

Do not show `73.4%`. Show the state, and when it is Inferred, say why in one line: `Detected from terminal title`.

Low confidence never auto-runs. It may still appear, below verified actions, and never pushes an obvious action out of the top five.

### Context Diff

When the new snapshot differs from the previous one in the same project, Context Mode can show the delta:

```
Previous   orbitfm / main
Current    orbitfm / feature/agent-workflows
Changes    branch changed · 4 files modified · 2 new commits
```

Useful when switching tasks. Not shown in Quick Mode.

### Context Bridge

A first-class way to hand the snapshot from one surface to the next:

```
Browser PR  →  IDE project  →  Terminal  →  Agent
```

Example: GitHub PR in the browser, open the project in the IDE, then send the diff to the agent. The bridge is the snapshot plus the selected action, not a hidden clipboard of everything the user has done.

---

## 4. Actions

### What Quick Mode shows

- 3–5 highest actions that are both relevant and sufficiently confident.
- The rest live behind search and `Show all`.
- Universal commands (launch, clone, search files) are reachable by typing, not stuffed into the suggestion list.
- Low-confidence items do not outrank obvious ones.

Better five useful actions than twenty-five plausible ones. The overlay is opened dozens of times a day.

### Search understands intent, not only titles

MVP is deterministic: aliases, keywords, fuzzy match. No model required.

| Query | Resolves to |
|---|---|
| `tests` | Run tests for this file |
| `branch` | Create branch |
| `github` | Open project on GitHub |
| `explain` | Ask agent to explain |
| `save` | Capture to Inbox |
| `error` | Investigate selected error |

Later, intent phrases such as `Prepare this file for review` may select a workflow. That is M3. It must stay predictable: if the match is weak, show candidates, do not run anything.

### Universal Command

The palette still works with no context:

```
> git clone
> open terminal
> search files
> launch browser
```

Context enriches the palette. It does not gate it. If context is unavailable, Quick Mode says so and Command Mode still searches the global command set.

### Pinned actions and stable shortcuts

Dynamic ranking may reorder the visible list. It must not rewrite bindings.

| Layer | May change between opens? |
|---|---|
| Dynamic ranking | Yes |
| Pinned actions | Only when the user changes them |
| Stable shortcuts (`Ctrl+1..9` on pins) | No |

Yesterday `Ctrl+2` opened GitHub. Today it still opens GitHub, even if AI review now ranks higher.

### Action Preview

Simple actions (copy path, open URL) run immediately.

Anything that mutates, leaves the machine, or is hard to undo opens a preview:

```
Create branch
Git · ModernByte/orbitfm
New branch     feature/contextual-actions
Base           main
[Cancel] [Create branch]
```

Preview is mandatory for: git push, PR creation, sending data to an AI, shell commands that are not on the safe list, file creation, system setting changes.

### Risk levels

Confirmation is not a generic “Are you sure?”. Risk is part of the action contract.

| Level | Examples | Behaviour |
|---|---|---|
| Safe | Copy path, open URL | Run immediately |
| Local | Tests, git status | Run immediately |
| Modify | Create branch, write a file | Preview, and Undo when the action supports it |
| External | Send to AI, open/create a PR | Explicit confirm that lists included and excluded data |
| Critical | Force push, kill process | Confirm with the exact target and the exact command |

External confirm example:

```
Send to agent?
Included    AuthService.cs · selection · project name
Excluded    environment variables · credentials · other open files
```

### Undo

Where the platform can do it honestly:

- delete a branch this action just created
- remove a file this action just wrote
- restore the previous setting
- restore the previous clipboard text
- roll a workflow back to the last reversible step

Undo is local, time-bounded, and never claimed for actions that already left the machine.

---

## 5. Workflows

A workflow is a user-visible sequence, not a hidden macro.

Examples:

**Review current changes** — git diff → collect files → send diff to AI → write a summary → save the report.

**Prepare release** — git status → tests → changelog → release branch → release notes.

**Investigate error** — capture the selection → search docs → send error + project to the agent → create a note.

Each run has:

- per-step status
- cancellation
- retry of the failed step only
- step results kept on the snapshot
- a hard stop before the next irreversible step unless the user already confirmed that step’s risk level

The user can assemble workflows from blocks (git, shell, AI, clipboard, notes). That composer is M2/M4, not MVP. MVP ships a few built-in workflows with the execution model above.

---

## 6. History is situations, not a command log

Do not store:

```
21:04 Open URL
21:05 Copy path
21:06 Git status
```

Store:

```
ModernByte / orbitfm
├── AuthService.cs
│   ├── Asked agent to explain
│   ├── Generated tests
│   └── Copied path
└── Pull Request #42
    ├── Summarized diff
    └── Opened in IDE
```

Grouped by application, project, file, URL, or task. Local only. Ring buffer. Obvious clear action. This is not a hidden activity journal. Retention and what is recorded are settings, defaulting to small and on-device.

Context Timeline (M2) is the UI for jumping back to a previous situation without remembering where it was open.

---

## 7. Quick Capture and Inbox

Selection + summon yields the usual verbs: note, task, translate, extract code, copy as Markdown, send to agent.

The default verb is **Capture to Inbox**. One key, no decision about the destination.

```
Inbox item
├── URL (if any)
├── Selected text
├── Source application
├── Project / file (from the snapshot)
├── Timestamp
└── Optional note
```

Triage happens later. Inbox is local.

---

## 8. Personal Action Memory

If the user repeatedly runs the same action in the same application or project, that action rises inside the dynamic list. Memory is:

- on device
- per app and per project, not a global smear
- unable to move pinned shortcuts
- resettable in one action

No cloud history.

---

## 9. AI and agents

AI is a citizen, not the product.

- Every send is an External action with an explicit payload preview.
- The payload is the snapshot fields the action declares, nothing more.
- Credentials, env files, and unrelated buffers are excluded by default.
- The agent receives a structured handoff, not a raw dump:

```
Task Handoff
├── Intent          (the action or the typed phrase)
├── Snapshot        (declared fields only)
├── Selection
├── Constraints     (what was excluded)
└── Expected result (explain, patch, review, note)
```

- Streaming results land in the overlay or a note. They do not mutate the snapshot.
- Offline and non-AI actions keep working when the agent is down.

---

## 10. Action Packs

A pack is data: rules, actions, aliases, and workflows. It is not another application.

Examples: Developer, DevOps, Browser Research, .NET, Git.

Installing a pack registers those definitions with the Action Registry. Packs cannot raise their own risk ceiling. A pack that wants `git push --force` still hits Critical confirmation.

Marketplace is M4. MVP can load one local pack from disk.

---

## 11. Keyboard

Host-native keys always work. Vim keys are optional.

| Key | Action |
|---|---|
| `↑ / ↓` | Move |
| `Enter` | Run |
| `Esc` | Back, then close |
| `Tab` | Next section / Context Mode |
| `Ctrl+K` | Command Mode |
| `Ctrl+1..9` | Run pinned action (stable) |
| `Ctrl+Enter` | Run with preview |
| `Ctrl+Shift+Enter` | Run as workflow |
| `Alt+Enter` | Alternate action |
| `Ctrl+H` | Context history |

Optional, off by default: `j/k`, `gg/G`, `/`.

Mouse works. It is not required.

---

## 12. Privacy boundary

- Snapshot fields are the only data an action may read.
- History and Inbox stay on disk, size-capped, user-clearable.
- No telemetry of window titles, URLs, or selections.
- App allow/deny list can suppress deep extraction. Those apps still get Universal Command.
- A failed extractor omits a field. It does not block the overlay.

---

## 13. Roadmap

This replaces the “add features whenever” reading of the earlier platform roadmaps. Platform phases still exist; they implement these milestones.

| Milestone | Ships |
|---|---|
| MVP | Overlay, Snapshot, 3–5 ranked actions, search (aliases + fuzzy), stable keys, Action Registry, unavailable fallback |
| M1 | Quick / Command / Context modes, pins, Preview, risk levels, Context Lock, Undo for supported actions |
| M2 | Inbox, Timeline, Context Diff, workflow runs with progress, cancel, retry-step |
| M3 | Action Memory, intent search, Task Handoff, agent workflows |
| M4 | Action Packs, plugin SDK, community workflows, integration API |

Do not start M3 before Preview and risk levels exist. An agent that can see a file before the user can see what will be sent is the wrong product.
