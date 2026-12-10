import SwiftUI

/// Says which side of the device boundary something sits on (docs/design/components/BoundaryBadge.md).
/// The words do the work: the colour and symbol are support, so it reads the same in greyscale.
/// System colours only until the brand's colour sets are added: the tint stands in for `tile`,
/// orange for `brass`.
struct BoundaryBadge: View {
    /// Where it goes, such as "Messages". Nil for the "On this device" form.
    let destination: String?

    init(leavesTo destination: String?) {
        self.destination = destination
    }

    var body: some View {
        let leaves = destination != nil
        Label {
            Text(destination.map { "Leaves this device: \($0)" } ?? "On this device")
                .foregroundStyle(.primary)
        } icon: {
            Image(systemName: leaves ? "arrow.up.right" : "lock")
                .foregroundStyle(leaves ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.tint))
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(leaves ? AnyShapeStyle(Color.orange.opacity(0.15)) : AnyShapeStyle(.tint.opacity(0.15))))
        .fixedSize(horizontal: false, vertical: true)
    }
}
