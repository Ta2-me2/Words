import Foundation

/// What the app says when an engine cannot be asked or an answer failed.
///
/// All of it in one place, because several screens ask the same engine and
/// somebody looking at a dimmed button is owed the same answer in each.
nonisolated enum AIText {

    /// Why an engine cannot be asked, or `nil` when it can.
    static func problem(_ readiness: AIReadiness) -> String? {
        switch readiness {
        case .ready:
            nil
        case .turnedOff:
            String(localized: "Apple Intelligence is turned off. Turn it on in System Settings, or install a model in Settings.")
        case .preparing:
            String(localized: "Apple Intelligence is still getting ready on this Mac. Try again in a few minutes.")
        case .unsupported:
            String(localized: "This Mac can’t run this model.")
        case .notInstalled(let name):
            String(localized: "\(name) isn’t installed. Install it in Settings, or choose Apple Intelligence there.")
        case .retired(let name):
            String(localized: "\(name) is no longer supported. Choose a new model in Settings, or Apple Intelligence.")
        case .needsSetup(let name):
            String(localized: "\(name) isn’t set up yet. Add its address, key and model in Settings, or choose another AI there.")
        }
    }

    /// Why a model is not offered for download, or `nil` when it is.
    static func offerProblem(_ offer: ModelOffer) -> String? {
        switch offer {
        case .installed, .recommended, .available:
            nil
        case .needsMemory(let needed, let has):
            String(localized: "Needs a Mac with \(needed) GB of memory or more. This one has \(has) GB.")
        case .needsDisk(let bytes, let free):
            String(localized: "Needs \(gigabytes(bytes)) free to download. \(gigabytes(free)) is free now.")
        }
    }

    /// What a model's class of power is called, and what it asks of the Mac.
    static func tierTitle(_ tier: LocalModel.Tier) -> String {
        switch tier {
        case .fast: String(localized: "Fast")
        case .medium: String(localized: "Medium")
        case .heavy: String(localized: "Heavy")
        }
    }

    static func tierNote(_ tier: LocalModel.Tier) -> String {
        let needed = LocalModel.models(in: tier).map(ModelAdvice.minimumRAM).max() ?? 0
        let kind = switch tier {
        case .fast: String(localized: "Small and quick.")
        case .medium: String(localized: "Balanced.")
        case .heavy: String(localized: "The most capable.")
        }
        return String(localized: "\(kind) Needs a Mac with \(needed) GB of memory.")
    }

    /// The one word beside the model that suits this Mac.
    static let recommendedBadge = String(localized: "Recommended")

    /// Under Gemma 3 from an earlier version, which is still on the disk.
    static let legacyNote = String(localized: "No longer supported. Remove it, then choose a model above.")

    /// What a mark beside a model's name means, said when the pointer rests on it.
    static func abilityHelp(_ ability: AICapabilities) -> String {
        if ability == .seesPictures {
            return String(localized: "Reads pictures on cards.")
        }
        return String(localized: "Can add words, write examples and change settings, with your approval.")
    }

    /// How far a Mac is from a model it cannot take: what it has, what is
    /// needed, and the share between them, for a gauge.
    struct Shortage: Equatable {
        let have: String
        let need: String
        let fraction: Double
    }

    static func shortage(_ offer: ModelOffer) -> Shortage? {
        switch offer {
        case .needsMemory(let needed, let has):
            return Shortage(have: String(localized: "This Mac \(has) GB"), need: String(localized: "Needs \(needed) GB"),
                            fraction: min(1, max(0, Double(has) / Double(needed))))
        case .needsDisk(let bytes, let free):
            return Shortage(have: String(localized: "Free \(gigabytes(free))"), need: String(localized: "Needs \(gigabytes(bytes))"),
                            fraction: min(1, max(0, Double(free) / Double(bytes))))
        case .installed, .recommended, .available:
            return nil
        }
    }

    static func gigabytes(_ bytes: Int64) -> String {
        let value = String(format: "%.1f", Double(bytes) / 1_000_000_000)
        return String(localized: "\(value) GB")
    }

    // MARK: - API

    /// Said once, when an API is first chosen: what leaves this Mac.
    static func cloudWarning(service: String, freeTier: Bool = false) -> String {
        let warning = String(localized: "Cards, card pictures, chats and Wordy’s memory will be sent to \(service).")
        return freeTier ? warning + " " + freeTierNote : warning
    }

    static var freeTierNote: String {
        String(localized: "On the free tier Google uses what you send to improve its products.")
    }

    /// The result of "Check connection" when it worked.
    static func connectionWorks(_ found: AICapabilities) -> String {
        var parts = [String(localized: "Works")]
        if found.contains(.seesPictures) { parts.append(String(localized: "reads pictures")) }
        if found.contains(.toolCalling) { parts.append(String(localized: "acts")) }
        return parts.joined(separator: " · ")
    }

    /// Why "Check connection" did not work, said beside the button.
    static func connectionProblem(_ failure: AIFailure, service: String) -> String {
        switch failure {
        case .noNetwork:
            String(localized: "Can’t reach \(service). Check the address and the connection.")
        case .badKey:
            String(localized: "\(service) didn’t accept the key. Check it and try again.")
        case .dailyLimit:
            String(localized: "Today’s free requests to \(service) are used up. They come back tomorrow.")
        case .rateLimited:
            String(localized: "\(service) says there are too many requests or the quota is used up. Try again later.")
        case .modelMissing(let name):
            String(localized: "\(service) has nothing called “\(name)”. Check the address and the model name.")
        case .contextFull, .unsupportedLanguage, .refused:
            String(localized: "\(service) wouldn’t take the test question.")
        case .timeout:
            String(localized: "\(service) took too long to answer.")
        case .serverError:
            String(localized: "\(service) is having problems. Try again later.")
        case .interrupted:
            String(localized: "The answer from \(service) was cut off. Try again.")
        case .other(let text):
            text
        }
    }

    /// The button under an error that offers another AI. The app never does
    /// this by itself.
    static func answerWith(_ title: String) -> String {
        String(localized: "Answer with \(title)")
    }

    /// What went wrong, said in the chat beside a card.
    static func chatProblem(_ failure: AIFailure, engineName: String, learning: String) -> String {
        switch failure {
        case .unsupportedLanguage:
            String(localized: "\(engineName) doesn’t support the language of this question yet. Try asking in English or \(learning).")
        case .refused:
            String(localized: "\(engineName) can’t help with that one. Try asking about the card another way.")
        case .rateLimited:
            String(localized: "Too many requests. Try again later.")
        case .dailyLimit:
            String(localized: "Today’s free requests are used up. They come back tomorrow.")
        case .timeout:
            String(localized: "The answer took too long. Try again.")
        case .serverError:
            String(localized: "\(engineName) is having problems. Try again later.")
        case .interrupted:
            String(localized: "The answer was cut off. Try again.")
        case .contextFull:
            String(localized: "This conversation got too long. Start over to keep asking.")
        case .noNetwork:
            String(localized: "No internet connection. Try again.")
        case .badKey:
            String(localized: "\(engineName) didn’t accept its key. Check it in Settings.")
        case .modelMissing(let name):
            problem(.notInstalled(name)) ?? ""
        case .other(let text):
            text
        }
    }

    /// What went wrong, said in a line that fits beside an example field.
    static func sentenceProblem(_ failure: AIFailure, word: String) -> String {
        switch failure {
        case .unsupportedLanguage:
            String(localized: "This model doesn’t support that language yet.")
        case .refused:
            String(localized: "Wordy couldn’t write a sentence for “\(word)”.")
        case .rateLimited:
            String(localized: "Too many requests. Try again later.")
        case .dailyLimit:
            String(localized: "Today’s free requests are used up. They come back tomorrow.")
        case .timeout:
            String(localized: "It took too long. Try again.")
        case .serverError:
            String(localized: "The service is having problems. Try again later.")
        case .interrupted:
            String(localized: "The answer was cut off. Try again.")
        case .contextFull:
            String(localized: "Wordy ran out of room. Try again.")
        case .noNetwork:
            String(localized: "No internet connection. Try again.")
        case .badKey:
            String(localized: "The key wasn’t accepted. Check it in Settings.")
        case .modelMissing(let name):
            problem(.notInstalled(name)) ?? ""
        case .other(let text):
            text
        }
    }
}
