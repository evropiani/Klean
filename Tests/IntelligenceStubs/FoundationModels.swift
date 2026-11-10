// A stand-in for Apple's FoundationModels module. It is never part of the
// app. Tests/typecheck-intelligence.sh uses it to type-check the part of
// Klean that passes pictures to Apple Intelligence, because that part needs
// the iOS 27 SDK and so is skipped when the app is built with Xcode 26.
//
// Only what Klean uses is declared here, with empty bodies. Declarations
// marked [26.5] are copied from the interface file of the real iOS 26.5 SDK.
// Those marked [27 docs] are new in iOS 27 and follow Apple's documentation
// (developer.apple.com/documentation/foundationmodels), so they are the
// ones to recheck if Apple changes the API.
import Foundation
import CoreGraphics
import ImageIO

public protocol ConvertibleFromGeneratedContent { init(_ content: GeneratedContent) throws }
public protocol ConvertibleToGeneratedContent {}
public protocol Generable: ConvertibleFromGeneratedContent, ConvertibleToGeneratedContent {}
extension String: Generable { public init(_ content: GeneratedContent) throws { self = "" } }   // [26.5]
public struct GenerationGuide<Value> {}

public struct GeneratedContent: Sendable, Equatable, Generable {                                  // [26.5]
    public init(_ content: GeneratedContent) throws { self = content }
    public func value<Value>(_ type: Value.Type = Value.self) throws -> Value where Value: ConvertibleFromGeneratedContent { fatalError() }
    public func value<Value>(_ type: Value.Type = Value.self, forProperty property: String) throws -> Value where Value: ConvertibleFromGeneratedContent { fatalError() }
    public func value<Value>(_ type: Value?.Type = Value?.self, forProperty property: String) throws -> Value? where Value: ConvertibleFromGeneratedContent { fatalError() }
}

public struct DynamicGenerationSchema: Sendable {                                                 // [26.5]
    public init(name: String, description: String? = nil, properties: [DynamicGenerationSchema.Property]) {}
    public init(name: String, description: String? = nil, representNilExplicitlyInGeneratedContent explicitNil: Bool, properties: [DynamicGenerationSchema.Property]) {}
    public init(name: String, description: String? = nil, anyOf choices: [DynamicGenerationSchema]) {}
    public init(name: String, description: String? = nil, anyOf choices: [String]) {}
    public init<Value>(type: Value.Type, guides: [GenerationGuide<Value>] = []) where Value: Generable {}
    public struct Property: Sendable {
        public init(name: String, description: String? = nil, schema: DynamicGenerationSchema, isOptional: Bool = false) {}
    }
}

public struct GenerationSchema: Sendable {                                                        // [26.5]
    public init(root: DynamicGenerationSchema, dependencies: [DynamicGenerationSchema]) throws {}
}

public struct GenerationOptions: Sendable, Equatable {                                            // [26.5]
    public struct SamplingMode: Sendable, Equatable {
        public static var greedy: SamplingMode { SamplingMode() }
    }
    public init(sampling: SamplingMode? = nil, temperature: Double? = nil, maximumResponseTokens: Int? = nil) {}
}

public protocol InstructionsRepresentable {}
extension String: InstructionsRepresentable {}                                                    // [26.5]
public struct Instructions: Sendable { public init(_ content: some InstructionsRepresentable) {} }
@resultBuilder public struct InstructionsBuilder {
    public static func buildExpression<I>(_ expression: I) -> I where I: InstructionsRepresentable { expression }
    public static func buildBlock(_ components: any InstructionsRepresentable...) -> Instructions { Instructions("") }
}

public protocol PromptRepresentable {}                                                            // [26.5]
extension String: PromptRepresentable {}                                                          // [26.5]
public struct Prompt: Sendable, PromptRepresentable { public init(_ content: some PromptRepresentable) {} }
@resultBuilder public struct PromptBuilder {
    public static func buildExpression<P>(_ expression: P) -> P where P: PromptRepresentable { expression }
    public static func buildBlock(_ components: any PromptRepresentable...) -> Prompt { Prompt("") }
}

public struct ImageAttachmentContent {}                                                           // [27 docs]
public struct Attachment<Content>: PromptRepresentable {                                          // [27 docs]
    public func label(_ label: String) -> Attachment<Content> { self }
}
extension Attachment where Content == ImageAttachmentContent {
    public init(_ cgImage: CGImage, orientation: CGImagePropertyOrientation? = nil) {}
}

public protocol Tool {}

public final class SystemLanguageModel: Sendable {                                                // [26.5]
    public static var `default`: SystemLanguageModel { SystemLanguageModel() }
    @frozen public enum Availability: Equatable, Sendable {
        public enum UnavailableReason: Equatable, Sendable {
            case deviceNotEligible
            case appleIntelligenceNotEnabled
            case modelNotReady
        }
        case available
        case unavailable(UnavailableReason)
    }
    public var availability: Availability { .available }
    public var isAvailable: Bool { true }
    public struct Variant: Sendable {                                                             // [27 docs]
        public let displayName: String
    }
    public var variant: Variant { Variant(displayName: "") }                                      // [27 docs]
}

public final class LanguageModelSession {                                                         // [26.5]
    @_disfavoredOverload public convenience init(model: SystemLanguageModel = .default, tools: [any Tool] = [], instructions: String? = nil) { self.init(marker: ()) }
    public convenience init(model: SystemLanguageModel = .default, tools: [any Tool] = [], @InstructionsBuilder instructions: () throws -> Instructions) rethrows { self.init(marker: ()) }
    public convenience init(model: SystemLanguageModel = .default, tools: [any Tool] = [], instructions: Instructions? = nil) { self.init(marker: ()) }
    init(marker: Void) {}

    public struct Response<Content> where Content: Generable {
        public var content: Content { fatalError() }
    }

    public func respond(schema: GenerationSchema, includeSchemaInPrompt: Bool = true, options: GenerationOptions = GenerationOptions(), @PromptBuilder prompt: () throws -> Prompt) async throws -> LanguageModelSession.Response<GeneratedContent> { fatalError() }
    public func respond<Content>(generating type: Content.Type = Content.self, includeSchemaInPrompt: Bool = true, options: GenerationOptions = GenerationOptions(), @PromptBuilder prompt: () throws -> Prompt) async throws -> LanguageModelSession.Response<Content> where Content: Generable { fatalError() }
}

public enum LanguageModelError: Error {                                                           // [27 docs]
    public struct ContextSizeExceeded: Sendable {}
    public struct RateLimited: Sendable {}
    public struct Refusal: Sendable {}
    public struct Timeout: Sendable {}
    public struct GuardrailViolation: Sendable {}
    public struct UnsupportedCapability: Sendable {}
    case contextSizeExceeded(ContextSizeExceeded)
    case rateLimited(RateLimited)
    case refusal(Refusal)
    case timeout(Timeout)
    case guardrailViolation(GuardrailViolation)
    case unsupportedCapability(UnsupportedCapability)
}
