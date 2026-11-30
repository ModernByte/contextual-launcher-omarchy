---
name: privacy-safety
description: Privacy boundary, app allow/deny, AI handoff redaction, external confirmations, local-only history, and no telemetry. Use for any feature that reads context, spawns, networks, or sends data to an agent.
---

# Privacy & Safety Skill

Source: `docs/PRODUCT.md` §9 and §12, `docs/PRODUCT-MAPPING.md`.

## Privacy boundary

- **Snapshot fields are the only data an action may read.**
- History and Inbox stay on disk, size-capped, user-clearable.
- **No telemetry** of window titles, URLs, selections, or clipboard.
- App allow/deny list can suppress deep extraction. Those apps still get Universal Command.
- A failed extractor omits a field; it never blocks the overlay.

## AI handoff (External action)

- Every send is External and gets an explicit payload preview.
- Payload = the snapshot fields the action **declares**, nothing more.
- Credentials, env, and unrelated buffers are excluded by default.
- The **service performs the send**; the overlay only displays the already-redacted payload.
- Structured handoff, not a raw dump:

```
Task Handoff
├── Intent          (action or typed phrase)
├── Snapshot        (declared fields only)
├── Selection
├── Constraints     (what was excluded)
└── Expected result (explain, patch, review, note)
```

- Streaming results do NOT mutate the snapshot.
- If no agent is configured, agent actions are **hidden**, not broken rows.
- Offline / non-AI actions keep working when the agent is down.

## Confirmation

- safe/local: none.
- modify: preview.
- external: confirm with include/exclude list.
- critical: confirm with exact target + exact command.

## Untrusted data

All external data (AI output, HTTP) is untrusted when displayed. Never execute it.

## Review checklist

- [ ] No network/spawn without an opt-in capability.
- [ ] External payload lists included **and** excluded data.
- [ ] No secrets, env, or unrelated files in a payload.
- [ ] History/Inbox are local, bounded, clearable.
- [ ] No logging of snapshot values to telemetry.
