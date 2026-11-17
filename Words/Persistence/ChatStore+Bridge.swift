import Foundation

extension ChatStore {

    /// Keeps one answered exchange of a Words EX chat in `Chats/` (DECISIONS п. 176).
    /// Nothing is kept for a chat with no id, for a language pair the library
    /// has no profile for, or when the file under that id is not a chat of
    /// Words EX or cannot be read: such a file is left exactly as it is.
    @discardableResult
    func recordBridgeAnswer(
        _ request: BridgeChat.Request, question: String, answer: String,
        engine: ChatModel, library: Library?, now: Date
    ) async -> Chat? {
        guard let id = request.chatID else { return nil }
        // What is queued must be on disk before the chat is read back.
        await flush()
        let existing: Chat?
        switch await lookup(id: id) {
        case .unreadable: return nil
        case .missing: existing = nil
        case .found(let chat): existing = chat
        }
        let profileID = library?.profiles.first {
            $0.learningCode == request.learningCode && $0.nativeCode == request.nativeCode
        }?.id
        guard let chat = BridgeChat.record(
            existing: existing, request: request, question: question, answer: answer,
            profileID: profileID, engine: engine, now: now)
        else { return nil }
        saveFromOutside(chat)
        return chat
    }
}
