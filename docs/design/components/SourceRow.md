# SourceRow

One source on the Connections screen, with the two choices the user makes for it: what Inglenook may do, and what a cloud brain may see.

It shows the source's name, one sentence on what is read (taken from its `ConnectorManifest`), a boundary badge, and two segmented controls: Off, Read, Read and write; and Nothing, Titles and times, Everything.

You provide the manifest entry and the current grant. Every source starts at Off and Nothing.

- The badge is worked out, never chosen by hand: "On this device" while the cloud level is Nothing or the chosen brain is on the device; "Leaves this device" with the provider's name otherwise.
- Never preselect a higher level, and never animate or colour a control to pull the user towards one.
- A planned source (Gmail, Photos, Home Assistant, Family) shows its sentence and the word "Planned", with the controls left out rather than disabled.

SwiftUI: a `Section` with two `Picker`s in `.segmented` style. Use `FooterText` for the sentence so it keeps full contrast.
