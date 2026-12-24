import SwiftUI

struct WhatsNewItem: Identifiable {
    let symbol: String
    let title: String
    let text: String
    var id: String { title }
}

/// What each version brings, shown once on the first start after updating to
/// it. Add an entry at the top with every update.
@MainActor
enum WhatsNew {
    /// Newest first.
    static let releases: [(version: String, items: [WhatsNewItem])] = [
        ("0.4.2", [
            WhatsNewItem(
                symbol: "house.fill",
                title: "Announcements From One Place",
                text: "Klean\u{2019}s announcements come only from evropiani.com now. The old site, kultr.cc, is gone, so Klean no longer asks it. Nothing else has changed."
            ),
        ]),
        ("0.4.1", [
            WhatsNewItem(
                symbol: "square.on.square",
                title: "Duplicates, Looked At Closely",
                text: "Only exact copies are ticked. Pictures that just look alike, such as two shots where somebody blinked, are listed after them, unticked."
            ),
            WhatsNewItem(
                symbol: "checkmark.shield",
                title: "The Last Copy Is Safe",
                text: "Klean now follows changes in Photos. When you delete the better copy there, the one that is left is no longer suggested, and Klean checks once more right before it deletes."
            ),
            WhatsNewItem(
                symbol: "heart",
                title: "Favorites and Edits Count at Once",
                text: "A photo you mark as a favorite later drops out of the suggestions. Photos you edited are looked at again: tap Scan for New Items in Clean Up once after this update."
            ),
        ]),
        ("0.4.0", [
            WhatsNewItem(
                symbol: "sparkles",
                title: "What\u{2019}s New",
                text: "This page, once after every update. Settings \u{2192} About \u{2192} What\u{2019}s New opens it again."
            ),
            WhatsNewItem(
                symbol: "house.fill",
                title: "A New Home",
                text: "The K apps now live at evropiani.com. Klean\u{2019}s announcements come from there, and the SideStore, AltStore and FlareStore source is evropiani.com/apps.json. The old link keeps working."
            ),
        ]),
    ]

    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    private static let seenKey = "whatsNewSeen"
    /// The last version before this page came in: an update from it or older
    /// counts from here.
    private static let firstWithPage = "0.3.0"

    /// Read once at launch, before anything this launch writes: whether Klean
    /// was used on this iPhone before.
    private static var ranBefore = false

    /// Call first thing at launch.
    static func noteLaunch() {
        // Made when the first analysis is saved.
        let folder = URL.applicationSupportDirectory.appending(path: "Klean", directoryHint: .isDirectory)
        ranBefore = FileManager.default.fileExists(atPath: folder.path)
    }

    /// The version whose news this person has seen: as recorded; for an
    /// update from 0.3.0 or older, 0.3.0; nil when new.
    private static var seen: String? {
        UserDefaults.standard.string(forKey: seenKey) ?? (ranBefore ? firstWithPage : nil)
    }

    /// Whether to open the page: on the first start after an update. On a new
    /// install, notes this version as seen.
    static func isDue() -> Bool {
        guard let seen, !newer(than: seen).isEmpty else {
            markSeen()
            return false
        }
        return true
    }

    static func markSeen() {
        UserDefaults.standard.set(version, forKey: seenKey)
    }

    /// What to list: every version since the one last seen, or this one when
    /// the page is opened again from Settings.
    static func pages() -> [(version: String, items: [WhatsNewItem])] {
        let missed = seen.map { newer(than: $0) } ?? []
        return missed.isEmpty ? Array(releases.prefix(1)) : missed
    }

    private static func newer(than seen: String) -> [(version: String, items: [WhatsNewItem])] {
        releases.filter { Announcement.compare($0.version, seen) > 0 && Announcement.compare($0.version, version) <= 0 }
    }
}

/// The page itself: the changes since the version last seen, and one button.
struct WhatsNewView: View {
    let onDone: () -> Void

    var body: some View {
        let pages = WhatsNew.pages()
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("What\u{2019}s New in Klean")
                        .font(.largeTitle.bold())
                    Text("Version \(WhatsNew.version)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 32)
                ForEach(pages, id: \.version) { page in
                    if pages.count > 1 {
                        Text("Klean \(page.version)")
                            .font(.title2.bold())
                    }
                    ForEach(page.items) { item in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: item.symbol)
                                .font(.title2)
                                .foregroundStyle(.tint)
                                .frame(width: 34)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.headline)
                                Text(item.text)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(action: onDone) {
                Text("Continue")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(24)
        }
    }
}
