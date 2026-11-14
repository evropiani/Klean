import SwiftUI

/// The person's choices, remembered between launches.
@MainActor
final class AppSettings: ObservableObject {
    private enum Key {
        static let intelligenceMode = "intelligenceMode"
        static let matchExistingAlbums = "matchExistingAlbums"
        static let suggestNewAlbums = "suggestNewAlbums"
        static let disabledCategories = "disabledCategories"
    }

    private let defaults = UserDefaults.standard

    /// How much to use the on-device Apple Intelligence model.
    @Published var intelligenceMode: IntelligenceMode {
        didSet { defaults.set(intelligenceMode.rawValue, forKey: Key.intelligenceMode) }
    }

    /// Whether Apple Intelligence may file items into albums the person made
    /// themselves, not just Klean's built-in ones.
    @Published var matchExistingAlbums: Bool {
        didSet { defaults.set(matchExistingAlbums, forKey: Key.matchExistingAlbums) }
    }

    /// Whether Apple Intelligence may come up with new albums when sorting.
    @Published var suggestNewAlbums: Bool {
        didSet { defaults.set(suggestNewAlbums, forKey: Key.suggestNewAlbums) }
    }

    /// Built-in albums the person does not want.
    @Published var disabledCategories: Set<AlbumCategory> {
        didSet { defaults.set(disabledCategories.map(\.rawValue).sorted(), forKey: Key.disabledCategories) }
    }

    init() {
        let defaults = UserDefaults.standard
        intelligenceMode = defaults.string(forKey: Key.intelligenceMode).flatMap(IntelligenceMode.init(rawValue:)) ?? .smart
        matchExistingAlbums = defaults.object(forKey: Key.matchExistingAlbums) as? Bool ?? true
        suggestNewAlbums = defaults.object(forKey: Key.suggestNewAlbums) as? Bool ?? true
        let disabled = defaults.stringArray(forKey: Key.disabledCategories) ?? []
        disabledCategories = Set(disabled.compactMap(AlbumCategory.init(rawValue:)))
    }

    var enabledCategories: Set<AlbumCategory> {
        Set(AlbumCategory.allCases).subtracting(disabledCategories)
    }

    var classifierOptions: Classifier.Options {
        Classifier.Options(enabledCategories: enabledCategories)
    }

    func isEnabled(_ category: AlbumCategory) -> Bool {
        !disabledCategories.contains(category)
    }

    func setEnabled(_ enabled: Bool, for category: AlbumCategory) {
        if enabled {
            disabledCategories.remove(category)
        } else {
            disabledCategories.insert(category)
        }
    }
}
