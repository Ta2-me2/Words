import Foundation

/// Questions about the card used to look at the answers by eye.
nonisolated public enum SampleQuestions {
    public static let card = "Wort: Fernweh\nПеревод: тоска по дальним странам\nПример: Ich habe Fernweh.\nПримечание: противоположность Heimweh."
    public static let questions = ["Чем отличается от Heimweh?", "Дай пример в прошедшем времени", "Как запомнить?"]
}

nonisolated public enum PerfPrompt {
    public static let system = "You are a patient language tutor inside a vocabulary app. The learner studies German; meanings are in Russian. Answer in the language of the question, briefly and precisely."
    public static let card = "Current card:\nWord: Fernweh\nMeaning: тоска по дальним странам\nExample: Ich habe Fernweh, wenn ich Fotos von Bergen sehe.\nNote: the opposite of Heimweh. The learner has not turned the card over yet."
    public static let question = "Объясни разницу между Fernweh и Heimweh, с двумя примерами."
    public static var text: String { card + "\n\n" + question }
    /// The same card and question with filler so the prompt is about 4000 tokens.
    public static var long: String {
        let filler = "Earlier in this chat the learner asked about German nouns, their genders, plural forms and compound words such as Handschuh, Wanderlust, Zeitgeist and Kindergarten. "
        return String(repeating: filler, count: 100) + "\n\n" + text
    }
}
