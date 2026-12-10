# BoundaryBadge

A small label that says which side of the device boundary something sits on. It is the system's way of keeping the privacy promise visible.

Two forms. **On this device**: `tile-wash` ground, lock symbol in `tile-ink`, text in `ink`. **Leaves this device**: `brass-wash` ground, arrow symbol in `brass-ink`, text in `ink`, followed by where it goes ("Claude", "ChatGPT", "your home network", "Claude Desktop"). Text is `caption-1`.

The same pair of colours marks rows in the **Sent log**: the host in `code`, the time in `ink-muted`, and one line saying which sources were sent at which level. The log never shows contents.

You provide the destination, or nothing for the on-device form. The badge appears beside the chosen brain in Ask, on every ProposalCard, on each SourceRow and on anything shared.

- The words do the work. The colour and symbol are support, and the badge must read correctly in greyscale.
- Brass means "leaves the device" and nothing else. Do not use it for warnings, stars or highlights.
- Never shorten "Leaves this device" to an icon alone.

SwiftUI: `Label` with `lock` or `arrow.up.right`, `.font(.caption.weight(.medium))`, in a `RoundedRectangle(cornerRadius: 8)`.
