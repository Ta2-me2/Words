import Foundation

extension LibraryStore {
    /// What the introduction decided, made real: one language, no words.
    @discardableResult
    func startFirstLanguage(_ result: IntroResult) -> LanguageProfile {
        let code: String
        switch result.learning {
        case .known(let known): code = known
        case .invented(let name, let flag): code = addCustomLanguage(name: name, flag: flag).id
        }
        return addProfile(
            name: LanguageCatalog.name(for: code),
            learningCode: code,
            nativeCode: result.meaningsCode,
            flag: result.learning.flag
        )
    }
}
