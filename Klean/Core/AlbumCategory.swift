import Foundation

/// A built-in album Klean can sort photos and videos into.
enum AlbumCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case selfies
    case people
    case pets
    case food
    case nature
    case city
    case vehicles
    case sports
    case events
    case documents
    case screenshots
    case screenRecordings
    case memes

    var id: String { rawValue }

    /// The album title Klean creates when no matching album exists yet.
    var albumName: String {
        switch self {
        case .selfies: return "Selfies"
        case .people: return "People"
        case .pets: return "Pets & Animals"
        case .food: return "Food & Drink"
        case .nature: return "Nature"
        case .city: return "City & Architecture"
        case .vehicles: return "Vehicles"
        case .sports: return "Sports"
        case .events: return "Events"
        case .documents: return "Documents"
        case .screenshots: return "Screenshots"
        case .screenRecordings: return "Screen Recordings"
        case .memes: return "Memes"
        }
    }

    /// Other titles that count as "the same album" when looking for an
    /// existing album to reuse, so a library that already has "Food" does not
    /// also get "Food & Drink". Compared after `AlbumTitle.normalize`.
    var aliases: [String] {
        switch self {
        case .selfies: return ["Selfie", "Selfies"]
        case .people: return ["People", "Persons", "Portraits", "Leute", "Menschen", "Personen"]
        case .pets: return ["Pets", "Animals", "Pets and Animals", "Tiere", "Haustiere"]
        case .food: return ["Food", "Food and Drink", "Food and Drinks", "Essen", "Essen und Trinken"]
        case .nature: return ["Nature", "Landscapes", "Nature and Landscapes", "Outdoors", "Natur", "Landschaft", "Landschaften"]
        case .city: return ["City", "Cities", "Architecture", "City and Architecture", "Buildings", "Stadt", "Architektur"]
        case .vehicles: return ["Vehicles", "Cars", "Cars and Vehicles", "Autos", "Fahrzeuge"]
        case .sports: return ["Sport", "Sports", "Sports and Fitness", "Fitness"]
        case .events: return ["Events", "Parties", "Party", "Celebrations", "Events and Celebrations", "Feiern"]
        case .documents: return ["Documents", "Docs", "Receipts", "Documents and Receipts", "Dokumente", "Belege"]
        case .screenshots: return ["Screenshots", "Screenshot", "Bildschirmfotos"]
        case .screenRecordings: return ["Screen Recordings", "Screen Recording", "Bildschirmaufnahmen"]
        case .memes: return ["Memes", "Meme"]
        }
    }

    /// SF Symbol used to represent the album in lists.
    var symbolName: String {
        switch self {
        case .selfies: return "person.crop.square"
        case .people: return "person.2"
        case .pets: return "pawprint"
        case .food: return "fork.knife"
        case .nature: return "leaf"
        case .city: return "building.2"
        case .vehicles: return "car"
        case .sports: return "figure.run"
        case .events: return "party.popper"
        case .documents: return "doc.text"
        case .screenshots: return "camera.viewfinder"
        case .screenRecordings: return "record.circle"
        case .memes: return "face.smiling"
        }
    }
}

/// Where an item should be filed.
enum AlbumTarget: Hashable, Sendable {
    /// One of Klean's built-in albums.
    case category(AlbumCategory)
    /// An album the person already has, matched by Apple Intelligence.
    case existing(title: String)
}

/// Why an item is suggested for deletion.
enum CleanupReason: String, Codable, CaseIterable, Identifiable, Sendable {
    case screenshot
    case screenRecording
    case meme
    case duplicate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .screenshot: return "Screenshots"
        case .screenRecording: return "Screen Recordings"
        case .meme: return "Memes"
        case .duplicate: return "Duplicates"
        }
    }

    var symbolName: String {
        switch self {
        case .screenshot: return "camera.viewfinder"
        case .screenRecording: return "record.circle"
        case .meme: return "face.smiling"
        case .duplicate: return "square.on.square"
        }
    }
}
