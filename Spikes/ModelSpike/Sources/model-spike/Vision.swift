import AppKit
import Foundation
import FoundationModels
import MLXFoundationModels
import SpikeCore

private func picture(for task: PictureTask) -> NSImage {
    let size = task.text == nil ? NSSize(width: 512, height: 512) : NSSize(width: 512, height: 256)
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor.white.setFill()
    NSRect(origin: .zero, size: size).fill()
    if let symbol = task.symbol,
       let base = NSImage(systemSymbolName: symbol, accessibilityDescription: nil),
       let drawn = base.withSymbolConfiguration(.init(pointSize: 360, weight: .regular)) {
        let tinted = NSImage(size: drawn.size, flipped: false) { rect in
            drawn.draw(in: rect)
            NSColor.black.setFill()
            rect.fill(using: .sourceAtop)
            return true
        }
        let fitted = NSSize(width: min(tinted.size.width, 440), height: min(tinted.size.height, 440))
        tinted.draw(in: NSRect(x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2,
                               width: fitted.width, height: fitted.height))
    } else if let text = task.text {
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 140), .foregroundColor: NSColor.black]
        let string = NSAttributedString(string: text, attributes: attributes)
        let box = string.size()
        string.draw(at: NSPoint(x: (size.width - box.width) / 2, y: (size.height - box.height) / 2))
    }
    image.unlockFocus()
    return image
}

func vision(_ model: SpikeModel) async throws {
    var options = GenerationOptions()
    options.temperature = 0
    options.maximumResponseTokens = 20

    let languageModel: any LanguageModel
    if model.family == .apple {
        guard case .available = SystemLanguageModel.default.availability else {
            try ResultStore.write(VisionResult(model: model.id, passed: 0, answers: [], sees: false,
                                               error: "Apple Intelligence unavailable"), to: Paths.result(model, "vision"))
            print("  unavailable")
            return
        }
        guard SystemLanguageModel.default.capabilities.contains(.vision) else {
            try ResultStore.write(VisionResult(model: model.id, passed: 0, answers: [], sees: false,
                                               error: "no vision capability"), to: Paths.result(model, "vision"))
            print("  no vision capability")
            return
        }
        languageModel = SystemLanguageModel.default
    } else {
        languageModel = Store.languageModel(for: model, capabilities: [.vision])
    }

    var answers: [String] = []
    var passed = 0
    var failure: String?
    for task in Scoring.pictures {
        do {
            let session = LanguageModelSession(model: languageModel)
            let image = picture(for: task)
            let response = try await session.respond(options: options) {
                task.prompt
                Attachment(image)
            }
            let answer = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            answers.append(answer)
            if Scoring.isCorrect(task, answer: answer) { passed += 1 }
            print("  \(task.id): \(answer)")
        } catch {
            failure = String(describing: error)
            answers.append("ERROR: \(failure!)")
            print("  \(task.id): ERROR \(failure!)")
        }
    }
    let result = VisionResult(model: model.id, passed: passed, answers: answers,
                              sees: Scoring.seesPictures(passed: passed), error: failure)
    try ResultStore.write(result, to: Paths.result(model, "vision"))
    print("  \(passed)/4 — sees pictures: \(result.sees)")
}
