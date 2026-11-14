import CoreGraphics
import Foundation
import ImageIO

/// Whether the on-device Apple Intelligence model can look at pictures here.
enum IntelligenceAvailability: Equatable {
    /// Ready. `model` is the name of the model on this device.
    case available(model: String)
    /// The model is still downloading or the system is busy; try again later.
    case modelNotReady
    /// Apple Intelligence is turned off in Settings.
    case notEnabled
    /// This device cannot run Apple Intelligence.
    case unsupportedDevice
    /// The model only accepts pictures from iOS 27 on.
    case requiresNewerSystem
    /// The app was built with an Xcode older than 27, whose SDK has no
    /// picture support, so this part of the app was left out of the build.
    case notIncludedInBuild

    var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }

    var explanation: String {
        switch self {
        case .available(let model):
            return "Ready, using \(model). Everything stays on this iPhone."
        case .modelNotReady:
            return "Apple Intelligence is still getting ready on this iPhone. Try again in a while."
        case .notEnabled:
            return "Apple Intelligence is turned off. Turn it on in Settings to use it here."
        case .unsupportedDevice:
            return "This device does not support Apple Intelligence."
        case .requiresNewerSystem:
            return "Looking at pictures with Apple Intelligence needs iOS 27 or later."
        case .notIncludedInBuild:
            return "This copy of Klean was built with an Xcode older than 27, which cannot include picture analysis with Apple Intelligence. Rebuild with Xcode 27 or later."
        }
    }
}

enum IntelligenceError: Error {
    /// The model cannot be used right now.
    case unavailable
    /// The model would not answer for this picture. Asking again will not help.
    case declined
}

/// Asks the on-device Apple Intelligence model (Apple's Foundation Models
/// framework) about one picture: what it shows, whether it is a meme, and
/// which album it belongs in.
enum IntelligenceAnalyzer {
    static let instructions = """
        You sort a person's photo library. Look at the image and answer exactly as asked.
        """

    static func prompt(isVideoFrame: Bool) -> String {
        """
        \(isVideoFrame ? "This image is a frame from a video." : "Look at this image.") Decide three things.
        subject: describe what it shows in at most eight words.
        kind: "meme" if it was made to be shared online, such as a picture with a joke caption, a reaction image, \
        a comic, or a post copied from social media. "screenshot" if it is a capture of a phone or computer screen. \
        "document" if it is a photographed or scanned page, receipt or note. "photo" if someone took it with a \
        camera. Otherwise "other".
        album: the one album from the list that fits the image best. Choose "\(IntelligencePolicy.noAlbumChoice)" \
        if no album clearly fits.
        """
    }
}

// The model accepts pictures starting with the iOS 27 SDK, which comes with
// Xcode 27. There is no direct way to ask "which SDK is this?", so the check
// is on the Swift compiler instead: Xcode 27 ships Swift 6.4, and Xcode always
// pairs a compiler with its own SDK. With an older Xcode this whole block is
// skipped and the app reports that the feature is not included.
#if canImport(FoundationModels) && compiler(>=6.4)
import FoundationModels

extension IntelligenceAnalyzer {
    static var availability: IntelligenceAvailability {
        guard #available(iOS 27.0, *) else { return .requiresNewerSystem }
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            return .available(model: model.variant.displayName)
        case .unavailable(.deviceNotEligible):
            return .unsupportedDevice
        case .unavailable(.appleIntelligenceNotEnabled):
            return .notEnabled
        default:
            return .modelNotReady
        }
    }

    /// Shows one picture to the model and returns its answer.
    ///
    /// - Parameters:
    ///   - albums: Titles the model may choose from. It answers with one of
    ///     them, or with "None".
    static func verdict(
        for image: CGImage,
        orientation: CGImagePropertyOrientation,
        isVideoFrame: Bool,
        albums: [String]
    ) async throws -> IntelligenceVerdict {
        guard #available(iOS 27.0, *) else { throw IntelligenceError.unavailable }

        // Constrain the answer to a fixed shape, so there is nothing to parse
        // and the model cannot invent an album.
        let none = IntelligencePolicy.noAlbumChoice
        let root = DynamicGenerationSchema(
            name: "Verdict",
            properties: [
                DynamicGenerationSchema.Property(
                    name: "subject",
                    description: "What the image shows, in at most eight words",
                    schema: DynamicGenerationSchema(type: String.self)
                ),
                DynamicGenerationSchema.Property(
                    name: "kind",
                    schema: DynamicGenerationSchema(name: "Kind", anyOf: IntelligenceVerdict.Kind.allCases.map(\.rawValue))
                ),
                DynamicGenerationSchema.Property(
                    name: "album",
                    schema: DynamicGenerationSchema(name: "Album", anyOf: albums + [none])
                ),
            ]
        )
        let schema = try GenerationSchema(root: root, dependencies: [])

        // A fresh session per picture: nothing carries over between items,
        // and the small context window never fills up.
        let session = LanguageModelSession(instructions: instructions)
        let question = prompt(isVideoFrame: isVideoFrame)
        // Greedy sampling: always the most likely answer, so the same
        // picture gets the same verdict every time.
        let options = GenerationOptions(samplingMode: .greedy)

        let content: GeneratedContent
        do {
            let response = try await session.respond(schema: schema, options: options) {
                question
                Attachment(image, orientation: orientation)
            }
            content = response.content
        } catch let error as LanguageModelError {
            switch error {
            case .guardrailViolation, .refusal:
                throw IntelligenceError.declined
            default:
                throw error
            }
        }

        let kindText = try content.value(String.self, forProperty: "kind")
        let albumText = try content.value(String.self, forProperty: "album")
        let subject = (try? content.value(String.self, forProperty: "subject")) ?? ""
        return IntelligenceVerdict(
            subject: String(subject.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)),
            kind: IntelligenceVerdict.Kind(rawValue: kindText) ?? .other,
            album: albumText == none ? nil : albumText
        )
    }

    /// Asks the model to group what the pictures show into new albums.
    ///
    /// The model is given label names with how many pictures show each, and
    /// the album names that already exist. Its answer is constrained to a
    /// fixed shape whose label choices are exactly the labels it was given,
    /// so it cannot invent labels. The caller checks the names.
    static func proposeAlbums(labels: [AlbumIdeas.LabelCount], avoid: [String]) async -> [AlbumProposal] {
        guard #available(iOS 27.0, *), availability.isAvailable, !labels.isEmpty else { return [] }

        // Labels as words ("sunset_sunrise" becomes "sunset sunrise"), and
        // the way back.
        var labelForText: [String: String] = [:]
        var texts: [String] = []
        var lines: [String] = []
        for item in labels {
            let text = item.label.replacingOccurrences(of: "_", with: " ")
            guard labelForText[text] == nil else { continue }
            labelForText[text] = item.label
            texts.append(text)
            lines.append("\(text) (\(item.count))")
        }

        let thing = DynamicGenerationSchema(name: "Thing", anyOf: texts)
        let album = DynamicGenerationSchema(
            name: "Album",
            properties: [
                DynamicGenerationSchema.Property(
                    name: "name",
                    description: "A short album name of one to three words",
                    schema: DynamicGenerationSchema(type: String.self)
                ),
                DynamicGenerationSchema.Property(
                    name: "things",
                    description: "The things from the list that belong in this album",
                    schema: DynamicGenerationSchema(arrayOf: thing, minimumElements: 1, maximumElements: 8)
                ),
            ]
        )
        let root = DynamicGenerationSchema(
            name: "AlbumIdeas",
            properties: [
                DynamicGenerationSchema.Property(
                    name: "albums",
                    schema: DynamicGenerationSchema(arrayOf: album, minimumElements: 1, maximumElements: AlbumIdeas.maximumIdeas)
                ),
            ]
        )

        let question = """
            A person's photo library has pictures of these things. The number of pictures is in brackets.
            \(lines.joined(separator: "\n"))

            Suggest up to \(AlbumIdeas.maximumIdeas) new photo albums. Each album collects pictures of related things \
            from the list. Give each album a short, natural name of one to three words, the kind of name a person \
            would give an album in the Photos app, such as "Game Night" or "Music". Do not use any of these names, \
            because albums with them already exist: \(avoid.joined(separator: ", ")).
            """

        do {
            let schema = try GenerationSchema(root: root, dependencies: [])
            let session = LanguageModelSession(instructions: "You help a person organise their photo library into albums.")
            let response = try await session.respond(schema: schema, options: GenerationOptions(samplingMode: .greedy)) {
                question
            }
            return proposals(in: response.content, labelForText: labelForText)
        } catch {
            // No ideas is an acceptable outcome: the sort goes ahead without.
            return []
        }
    }

    /// Reads the albums out of the model's answer.
    private static func proposals(in content: GeneratedContent, labelForText: [String: String]) -> [AlbumProposal] {
        guard case .structure(let root, _) = content.kind,
              case .array(let albums)? = root["albums"]?.kind
        else { return [] }
        return albums.compactMap { album -> AlbumProposal? in
            guard case .structure(let properties, _) = album.kind,
                  case .string(let name)? = properties["name"]?.kind,
                  case .array(let things)? = properties["things"]?.kind
            else { return nil }
            let labels = things.compactMap { thing -> String? in
                guard case .string(let text) = thing.kind else { return nil }
                return labelForText[text]
            }
            return AlbumProposal(title: name, labels: labels)
        }
    }
}

#else

extension IntelligenceAnalyzer {
    static var availability: IntelligenceAvailability { .notIncludedInBuild }

    static func verdict(
        for image: CGImage,
        orientation: CGImagePropertyOrientation,
        isVideoFrame: Bool,
        albums: [String]
    ) async throws -> IntelligenceVerdict {
        throw IntelligenceError.unavailable
    }

    static func proposeAlbums(labels: [AlbumIdeas.LabelCount], avoid: [String]) async -> [AlbumProposal] {
        []
    }
}

#endif
