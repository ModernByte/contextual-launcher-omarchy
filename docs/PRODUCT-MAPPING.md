# Product mapping — Omarchy 4

The product is defined in [PRODUCT.md](PRODUCT.md) and [UX-SPEC.md](UX-SPEC.md). This file only says how Omarchy hosts it.

## Host

| Product piece | Omarchy kind |
|---|---|
| Brain, snapshot, rules, risk, workflows, agent handoff | `service` |
| The one overlay | `overlay` |
| Ambient project + confidence | `bar-widget` |
| Packs, history, inbox triage, locks | `panel` |

Summon is one chord (default aligned with the user’s command-palette habit, not a second mystery shortcut). The bar widget only summons. It does not execute.

Visuals use Omarchy theme tokens, type, blur, and motion. The product’s “minimal command surface” is a layout rule inside that theme, not a private theme.

## Snapshot vs Hyprland

- The service listens to focus and title.
- On summon it copies live context into `sessionSnapshot`.
- Further Hyprland signals update `liveContext` only.
- Context Lock stores the pinned snapshot in plugin settings and reapplies it on the next summon until unlock.
- Overlay QML never calls `hyprctl` to “see what’s focused now” while a session is open.

## Agents

Task Handoff is an External action. The confirm view lists included snapshot fields and the exclusion set (env, credentials, other buffers). The service performs the send. The overlay only displays the payload the service already redacted.

If no agent is configured, agent actions are hidden, not shown as broken rows. Universal commands and local git actions remain.

## Main thread

Preview, workflow ticks, and search filtering are data the service already prepared. The overlay must not stat a git repo, parse a diff, or call the network on the UI thread.

## What Omarchy should not do

- Do not fork the product into a Raycast clone with a different information architecture. Same three modes, same risk table, same snapshot rules.
- Do not auto-run the top action when the overlay opens.
- Do not retint pinned shortcuts when scores change.
- Community themes must not be required to know about this plugin. Tokens only.

## Degradation

If the shell cannot read the focused window, the overlay still opens: header `No project context`, Command Mode intact, banner `Context limited`. No modal error.
