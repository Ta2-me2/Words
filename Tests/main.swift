import Foundation

// The domain model, the scheduler, the queue and the file store have no
// framework dependencies, so they can be checked without building or launching
// the app. Everything the learning loop promises is verified here.

var failures = 0

func check(_ label: String, _ condition: Bool) {
    print(condition ? "  PASS  \(label)" : "  FAIL  \(label)")
    if !condition { failures += 1 }
}

func section(_ title: String) { print("\n\(title)") }

let calendar = Calendar.current

/// A fixed moment, so nothing here depends on the hour the checks are run.
func moment(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

extension JSONDecoder {
    /// The decoder the app itself uses.
    static var words: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

func days(between start: Date, and end: Date) -> Int {
    calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
}

checkScheduler()
checkDueAcrossClockChanges()
checkQueue()
await checkDeckCounts()
checkDailyLimits()
checkLibrary()
checkScheduleMigration()
checkWordActionPrompts()
checkNewerLibrary()
checkUnknownValues()
checkOrphanedWords()
checkWordTableOrder()
await checkLibraryTable()
checkForgetting()
checkDecks()
await checkSubdecks()
checkInsights()
checkReviewTally()
checkMatureLine()
checkStatisticsData()
checkActivityLayout()
checkImport()
checkListPrompt()
checkListHint()
checkAssistantBrief()
checkAssistantConversation()
checkGames()
await checkPractice()
checkEndless()
await checkSession()
await checkPracticeOptions()
checkStreak()
await checkResume()
await checkAudio()
await checkAudioBatch()
await checkAssociations()
await checkPhotoIntake()
await checkAnki()
await checkAnkiDecks()
checkAnkiReading()
checkAnkiEntities()
checkAnkiPlaceholders()
checkAnkiPlanFigures()
checkVoiceCatalogue()
await checkPersistence()
await checkSaving()
await checkSaveFailure()
await checkFilesGoAfterTheLibrary()
await checkStore()
await checkSetAsideLibrary()
await checkFillingInApplied()
await checkInbox()
await checkRemoval()
await checkRemovalFiles()
checkExchange()
checkRecordingLimit()
await checkExportWhileWriting()
checkExportModel()
checkZipLimits()
checkZipReading()
checkExportReplacing()
checkIncompletePackage()
await checkPackageProfileIDs()
checkFillingIn()
checkSameness()
checkImportSameness()
checkAudioSameness()
checkAnkiDeckSameness()
checkEntryFields()
await checkAIMarks()
await checkAIMarksInStore()
checkBridge()
checkBrowserConnection()
checkDictation()
checkDictationProgressReading()
await checkDictationStoreReading()
await checkDictationStoreWriting()
await checkDictationStoreOnQuit()
await checkDictationStoreEditing()
checkSentencePrompt()
await checkSentenceRun()
checkUnspacedSentences()
checkAIChoiceAndTexts()
await checkAIStream()
await checkAIHub()
await checkSentencesOnEngine()
await checkCardAssistantOnEngine()
checkWordyStates()
checkWordyMind()
checkWordyLayer()
checkWordyBesideTheChat()
await checkWordyFromAssistant()
checkWordyStill()
checkWordyTransitions()
checkWordyDriver()
checkChatWindowPlacement()
checkStudyKeys()
checkServerSentEvents()
try checkAPIStreams()
checkAPIFailures()
checkAPIRequests()
try checkAPIConnection()
await checkAPISession()
await checkAPIFailuresReachCaller()
await checkAPIEngine()
await checkAPIProbe()
await checkAPIKeyStaysOut()
await checkAPISettingsPieces()
await checkAPIRefusedTemperature()
checkModelCatalog()
await checkModelAdviceAndHub()
checkModelFolder()
await checkModelInstaller()
await checkModelDownloader()
checkRetention()
checkLanguageRules()
checkPhrasesKeepTheirArticle()
checkCustomLanguages()
checkNewLanguageDefaults()
checkLanguageMigration()
checkGreetings()
await checkSameLanguagePair()
await checkSameLanguageFromBrowser()
checkChats()
await checkChatStore()
await checkCardChatRecording()
checkChatContext()
checkChatHistory()
await checkChatContinuation()
await checkAPIHistory()
await checkChatsSection()
checkWordyMemory()
await checkMemoryStore()
checkMemoryParsing()
checkLearnerTrends()
await checkMemoryInPrompt()
await checkMemoryFromChat()
checkMemoryMarksInChat()
await checkForgetEverything()

print("")
if failures == 0 {
    print("all checks passed")
} else {
    print("\(failures) check(s) failed")
    exit(1)
}
