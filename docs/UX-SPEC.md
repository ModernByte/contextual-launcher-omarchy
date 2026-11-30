# Contextual Launcher — Interaction spec

Version: 1.1.1-design

Normative behaviour for the overlay. Platform packages say how this is hosted. They do not redefine it.

## Session

```
summon
  → take Snapshot (or reuse Lock)
  → Quick Mode
  → user acts | refreshes | locks | switches mode | dismisses
dismiss
  → drop session snapshot
  → if Lock preference exists, keep it for next summon
```

While the session is open:

- compositor focus events update the *live* context only
- the session snapshot is immutable except via explicit Refresh
- Lock writes/clears a persistent preference; it does not rewrite the current session snapshot mid-flight
- an in-flight action keeps the snapshot id it started with, even if the user refreshes afterwards
- UI never calls side effects; only `executeAction(actionId, snapshotId)` and related service APIs

## Header

One line, always visible in Quick and Command:

```
Visual Studio Code · AuthService.cs · ModernByte
```

Secondary glyph for confidence:

- verified: no extra chrome, or a quiet “ready”
- inferred: `inferred · terminal title`
- mixed: show the weakest field that an action on screen depends on

Context Mode expands every snapshot field and its source.

Empty context:

```
No project context
Search commands
```

## Quick list

- Maximum 5 rows.
- Each row: label, one-line reason (`Send file context to your configured agent`), optional shortcut.
- First row is focused.
- `Enter` runs it according to its risk level.
- If fewer than 2 actions are worth showing, still open the overlay. Do not invent filler.

## Command Mode

- Same window. Search field is already focused in Quick; the first character enters Command Mode.
- Results: actions, workflows, pinned, then universal commands.
- Ranking: pinned match, then alias exact, then fuzzy, then inferred-context matches last.
- A workflow match shows the step count, not a fake single action.

## Context Mode

Sections, in order:

1. Snapshot fields and sources
2. Lock / Refresh
3. Diff against previous snapshot in this project
4. Related resources (repo, PR, terminal cwd) if verified
5. Situation history for this project
6. Inbox capture for this snapshot

No analytics charts.

## Preview and confirm

Preview is a state of the same overlay, not a second window.

- Title = action label
- Body = concrete parameters (branch name, file path, payload include/exclude)
- Primary button label is the verb (`Create branch`), never `OK`
- `Esc` returns to the list with the snapshot intact
- Critical actions require the primary button; Enter alone does not confirm unless focus is already on that button

## Workflow run

Replace the list with steps:

```
Review current changes          2/5
✓ git diff
● collect changed files
○ send diff
○ summary
○ save report
[Cancel]
```

- Cancel stops before the next step. Completed irreversible steps are not pretended away.
- A failed step shows the error and `Retry step`.
- Risk confirmation is per step, the first time that step would cross Modify / External / Critical.

## Failure

| Failure | Overlay |
|---|---|
| Extractor timeout | Omit field, mark inferred or unavailable |
| Service degraded | Banner `Context limited`, Command Mode still works |
| Action error | Inline under the row or on the run view; list stays usable |
| Agent unreachable | That action disabled with a reason; others unchanged |

## Motion

- Open: short fade/scale already used by the host shell. Target under one frame to interactive.
- Mode change: content crossfade, no layout jump of the search field.
- Do not animate ranking changes while the user is moving the selection.

## Copy

- Short labels. Verb first.
- Reasons state the evidence (`Detected project: .NET`), not the implementation (`extractor git.luau`).
- Never say “AI thinks you want”.



## Empty, loading, and degraded states

Do not block overlay open on full extraction.

| State | When | UX |
|---|---|---|
| Opening | Summon received | Overlay opens immediately with header from base compositor data |
| Context loading | Extractors still running | Header shows known fields; list may show 0–N actions and grow; no spinner that blocks input |
| Context ready | Snapshot frozen | Normal Quick / Command / Context |
| No context | No project/file/url | Header `No project context`; Universal Commands in Command Mode; Quick may be empty without filler |
| No matching actions | Search yields nothing | Empty state with short hint; search field stays focused |
| Agent unavailable | Agent action would apply but agent is down/unconfigured | Row hidden or disabled with one-line reason; other actions unchanged |
| Snapshot stale / lock invalid | Locked target missing or project closed | Banner + reason; Unlock and Refresh offered; Universal Commands work |
| Service degraded | Pipeline partially down | Banner `Context limited`; Command Mode still works |
| Workflow cancelled | User cancelled mid-run | Show completed steps honestly; do not claim undo for irreversible steps already done |
| Action error | Single action failed | Inline error under row or on run view; overlay stays open |

Ranking must not reorder the list while the selection index is moving. New candidates may appear below after load, without stealing focus.

## Non-goals for the overlay

- Chat transcript as the primary UI
- Always-on suggestion toasts outside the overlay
- Auto-execution on focus change
- Showing confidence as a percentage
- Reordering pinned shortcuts because a score changed
