# Contextual Launcher — Scenarios & UX Flows (Omarchy)

## Primary UX Flows (Agentic + Keyboard-first)

### 1. Developer + Agent
1. Focused buffer in Neovim/Cursor.
2. Super/Alt + Space → Contextual Overlay appears instantly.
3. Top actions:
   - Ask agent to explain / refactor / write tests
   - Create PR
   - Open on GitHub
   - Generate commit message
4. One keystroke sends the current context or selection to the configured agent.

### 2. Error → Agent
1. Stack trace or error message is selected.
2. Overlay offers “Send to agent”, “Search similar issues”, “Create ticket”.

### 3. Browser Research
1. Technical article or documentation page.
2. Actions: Summarize, Save to notes, Extract code samples, Ask agent “how does this apply to my codebase”.

### 4. Terminal / Remote
1. SSH session or local terminal in a project.
2. Context-aware git and project actions plus “Ask agent about this output”.

### 5. Pure Keyboard Flow
- Open overlay
- Type a few letters to filter
- Enter or number shortcut to execute
- Never need the mouse

## Visual Character

- Uses exact Omarchy theme tokens, blur, shadows and motion.
- Context header is compact and elegant.
- Actions are large enough for fast scanning yet dense enough for power users.
- Feels like a natural extension of the Quattro shell, not a third-party tool.

## Integration Points

- Can be bound to the same chord many users already use for the Omarchy menu.
- Bar widget provides ambient awareness.
- Full panel for power configuration and rule editing.
