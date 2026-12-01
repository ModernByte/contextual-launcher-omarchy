import QtQuick

// Contextual Launcher — the single placeholder palette (Omarchy / Quickshell).
//
// Invariant 12: the UI uses theme tokens, never literal colours. There is no
// Omarchy theme on this machine, so the values below are the ONE place a colour
// is written down; every UI entry reads them from here.
//
// TODO-theme (single integration point): replace these values with the shell's
// tokens. Each line names the Omarchy/Material-style role it stands for, so the
// swap is mechanical:
//
//   surface        -> surface / surfaceContainer
//   surfaceSunken  -> surfaceContainerLowest
//   text           -> onSurface
//   textMuted      -> onSurfaceVariant
//   textFaint      -> outline
//   textDim        -> outlineVariant
//   accent         -> primary
//   error          -> error
//   scrim          -> scrim at 50% (overlay backdrop)
//   modalScrim     -> scrim at 40% (preview backdrop)
//   fontMono       -> the shell's monospace family
//
// Radii, spacing and font sizes stay in each entry's own `tokens` object: they
// are layout metrics, not host theme values.

QtObject {
    readonly property color surface: "#1e1e2e"
    readonly property color surfaceSunken: "#181825"
    readonly property color text: "#cdd6f4"
    readonly property color textMuted: "#a6adc8"
    readonly property color textFaint: "#6c7086"
    readonly property color textDim: "#585b70"
    readonly property color accent: "#89b4fa"
    readonly property color error: "#f38ba8"
    readonly property color scrim: "#80000000"
    readonly property color modalScrim: "#66000000"
    readonly property color transparent: "transparent"
    readonly property string fontMono: "monospace"
}