import AppKit
import SwiftUI

enum WaveLockIcon: String, CaseIterable, Identifiable, Sendable {
    case aurora = "Aurora", ember = "Ember", orchid = "Orchid"
    case glacier = "Glacier", macintosh = "Macintosh", copper = "Copper"
    case cobalt = "Cobalt", jade = "Jade", titanium = "Titanium"

    static let defaultIcon: WaveLockIcon = .titanium
    var id: String { rawValue }

    @MainActor private static var images: [WaveLockIcon: NSImage] = [:]

    @MainActor var image: NSImage? {
        if let cached = Self.images[self] { return cached }
        guard let url = Bundle.main.url(forResource: rawValue, withExtension: "icns") else {
            return nil
        }
        guard let image = NSImage(contentsOf: url), image.isValid else { return nil }
        Self.images[self] = image
        return image
    }

    @MainActor var menuImage: NSImage? {
        guard let small = image?.copy() as? NSImage else { return nil }
        small.size = NSSize(width: 22, height: 22)
        small.isTemplate = false
        return small
    }
}

/// A single preference for the running Dock tile and all observing views.
@MainActor final class WaveLockStore: ObservableObject {
    static let shared = WaveLockStore()
    static let key = "audioLane.waveLock.icon.v1"
    private let defaults: UserDefaults
    @Published private(set) var selection: WaveLockIcon

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selection = defaults.string(forKey: Self.key).flatMap(WaveLockIcon.init(rawValue:)) ?? .defaultIcon
    }

    func select(_ icon: WaveLockIcon) {
        guard icon == .defaultIcon || icon.image != nil else { return }
        selection = icon
        defaults.set(icon.rawValue, forKey: Self.key)
        apply()
    }

    /// Call from applicationDidFinishLaunching to restore a saved alternate.
    func apply() {
        NSApp?.applicationIconImage = selection == .defaultIcon ? nil : selection.image
    }
}

@MainActor struct WaveLockImage: View {
    @ObservedObject private var store: WaveLockStore
    init(store: WaveLockStore? = nil) {
        self.store = store ?? WaveLockStore.shared
    }
    var body: some View {
        Group {
            if let image = store.selection.image ?? WaveLockIcon.defaultIcon.image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: "headphones").resizable().scaledToFit()
            }
        }
        .accessibilityLabel(Text("AudioLane, " + store.selection.rawValue))
    }
}

@MainActor struct WaveLockPicker: View {
    @ObservedObject private var store: WaveLockStore
    init(store: WaveLockStore? = nil) {
        self.store = store ?? WaveLockStore.shared
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Icon color").font(.headline)
            Text("Your color appears in the menu bar. Finder always shows Titanium.")
                .font(.callout)
                .foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 84)), count: 3), spacing: 10) {
                ForEach(WaveLockIcon.allCases) { icon in
                    let selected = store.selection == icon
                    let image = icon.image
                    Button {
                        store.select(icon)
                    } label: {
                        VStack(spacing: 2) {
                            if let image = image {
                                Image(nsImage: image).resizable().interpolation(.high)
                                    .frame(width: 56, height: 56)
                            }
                            Text(icon.rawValue).font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .background(RoundedRectangle(cornerRadius: 12)
                            .fill(Color.accentColor.opacity(selected ? 0.10 : 0)))
                        .overlay(RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2))
                        .overlay(alignment: .topTrailing) {
                            if selected {
                                Image(systemName: "checkmark.circle.fill")
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(Color.white, Color.accentColor)
                                    .padding(4)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(image == nil)
                    .accessibilityLabel(Text(icon == .defaultIcon ? icon.rawValue + ", default" : icon.rawValue))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Button("Restore Titanium") { store.select(.defaultIcon) }
                .disabled(store.selection == .defaultIcon)
        }
        .frame(minWidth: 280, idealWidth: 320, maxWidth: 420)
    }
}
