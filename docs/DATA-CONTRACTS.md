# Contextual Launcher — Data contracts

Version: 1.1.1-design  
Normative. Platform packages map these types to Luau / QML / JS; they do not redefine fields.

## ContextField

Confidence belongs to a field of the snapshot, not to an action score.

```
ContextField {
  value: any | null
  source: "compositor" | "extractor" | "clipboard" | "selection" | "integration" | "user"
  confidenceState: "verified" | "inferred" | "unavailable"
  reason: string?          -- e.g. "terminal title", "IDE integration"
}
```

## Snapshot

```
Snapshot {
  id: string               -- unique per freeze; actions bind to this id
  takenAt: number
  locked: boolean
  fields: {
    application: ContextField
    title: ContextField
    class: ContextField
    pid: ContextField
    workspace: ContextField
    output: ContextField
    project: ContextField  -- git root / project name
    file: ContextField
    url: ContextField
    selection: ContextField
    clipboardText: ContextField
  }
  derived: {
    isBrowser: boolean
    isTerminal: boolean
    isEditor: boolean
    isMedia: boolean
    isPrivate: boolean
  }
}
```

Live context uses the same shape. Only the service mutates live context. UI never reads live context for action execution while a session snapshot exists.

## ActionDefinition

Registry entry. Does not carry runtime score.

```
ActionDefinition {
  id: string
  label: string
  description: string?
  icon: string?
  category: string
  aliases: string[]        -- search keywords
  riskLevel: "safe" | "local" | "modify" | "external" | "critical"
  requiredContext: string[]  -- field names that must be non-unavailable, or empty for universal
  supportsPreview: boolean
  supportsUndo: boolean
  cancellable: boolean
  -- implementation (platform-specific function refs)
  buildPreview(snapshotId) -> PreviewModel?
  execute(snapshotId) -> Result
  cancel(runId)? -> ()
  undo(runId)? -> Result
}
```

## ActionCandidate

What the UI lists after scoring.

```
ActionCandidate {
  actionId: string
  score: number            -- relevance ranking only
  contextConfidence: "verified" | "inferred" | "unavailable"
                         -- weakest required field of this action
  matchReason: string      -- one line shown under the label
  pinned: boolean
  stableShortcut: string?  -- e.g. "Ctrl+2"; only for pins
}
```

`score` and `contextConfidence` are independent. A high score with `inferred` still cannot auto-run and sorts below verified peers of similar score when filling the Quick top-5.

## Execution API (UI → service only)

UI never executes side effects itself.

```
executeAction(actionId: string, snapshotId: string) -> RunHandle
confirmAction(runId: string) -> ()
cancelRun(runId: string) -> ()
undoRun(runId: string) -> ()
refreshSnapshot() -> Snapshot
lockSnapshot() -> ()
unlockSnapshot() -> ()
```

Service applies risk policy, binds the run to the snapshot id, logs, and returns progress through state.

## Locked snapshot persistence

```
LockedSnapshotPreference {
  snapshot: Snapshot       -- frozen fields at lock time
  lockedAt: number
  valid: boolean           -- false if project/file no longer resolvable
  invalidReason: string?   -- "file missing", "project closed", ...
}
```

Behaviour is defined in PRODUCT.md § Context Lock.

## Integration API (agent provider)

A provider is an external program or service that receives a Task Handoff payload.
The launcher never sends a snapshot over the network unless a provider is configured
and the action is explicitly confirmed.

```
AgentProvider {
  id: string
  label: string
  kind: "clipboard" | "command" | "http"
  -- command kind: argv template; {{payload}} is replaced with a temp file path
  command: { argv: string[] }?
  -- http kind
  endpoint: string?
  headers: map<string,string>?
}
```

Rules:
- Default provider is `clipboard` (copy payload, no network). This is always available.
- A provider receives only declared handoff fields (PRODUCT.md § Task Handoff).
- Invocation happens through `executeAction`, risk-gated as `external`.
- If invocation fails, the payload remains on the clipboard and the result says so.
- Provider configuration is a preference, not part of the snapshot.
