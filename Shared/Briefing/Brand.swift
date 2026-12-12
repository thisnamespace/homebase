import SwiftUI

/// The brand's colours (docs/design/brand.md), from the colour sets in each target's asset
/// catalogue. Here because Shared/Briefing is the one folder the widget shares with the apps.
///
/// Four colours carry meaning, and each always sits beside its word or symbol:
/// the tint for your decision, ember for waiting for you, brass for leaves this device, and
/// danger for delete or denied. Surfaces and text use the system's own colours.
enum Brand {
    /// Your decision, as tinted text on plaster or `tileWash`. The tint itself is `Color.accentColor`.
    static let tileInk = Color("TileInk")
    static let tileWash = Color("TileWash")
    /// Text and icons on a tile fill, such as the label of a prominent button.
    static let onTile = Color("OnTile")
    /// Waiting for you: the dot on a proposal, a clash marker.
    static let ember = Color("Ember")
    /// Clash and overdue wording.
    static let emberInk = Color("EmberInk")
    static let emberWash = Color("EmberWash")
    /// Leaves this device.
    static let brass = Color("Brass")
    static let brassInk = Color("BrassInk")
    static let brassWash = Color("BrassWash")
    /// Denied, and the label of a destructive button in a list, where the system's red is too light.
    /// Destructive buttons still take `role: .destructive`.
    static let danger = Color("Danger")
    static let dangerWash = Color("DangerWash")
}
