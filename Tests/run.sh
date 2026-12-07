#!/bin/zsh
# Compiles the model, the scheduler, the queue and the store on their own and
# runs the checks in main.swift. None of them needs SwiftUI, a window or a
# running application.
set -e
cd "$(dirname "$0")"

# The binary goes into a folder of its own, so two runs at once (two sessions,
# a terminal and a build) never replace each other's file. The fixtures are
# read from the current folder, hence the cd above and the run from here.
BUILD=$(mktemp -d "${TMPDIR:-/tmp}/words-modelchecks.XXXXXX")
trap 'rm -rf "$BUILD"' EXIT

swiftc -swift-version 6 -default-isolation MainActor -O \
  ../Words/Model/*.swift \
  ../Words/Scheduling/*.swift \
  ../Words/Persistence/*.swift \
  ../Words/Anki/*.swift \
  ../Words/Exchange/*.swift ../Words/Bridge/*.swift \
  ../Words/DesignSystem/DueText.swift ../Words/DesignSystem/ActivityLayout.swift \
  ../Words/Features/Study/StudySession.swift ../Words/Features/Export/ExportModel.swift ../Words/Features/Companion/SentenceMaker.swift ../Words/Features/Companion/SentenceWriter.swift ../Words/Features/Companion/SentenceMaker+Companion.swift ../Words/AI/AIHub.swift ../Words/AI/ModelFolder.swift ../Words/AI/ModelDownloader.swift ../Words/AI/APITransport.swift ../Words/AI/APIExchange.swift ../Words/AI/APIPace.swift ../Words/AI/APIEngine.swift ../Words/AI/TranscriptHistory.swift ../Words/AI/APIProbe.swift ../Words/AI/APIKeyStore.swift ../Words/AI/APIKeySync.swift ../Words/AI/APIConnectionStore.swift ../Words/AI/APIAcknowledgement.swift ../Words/Features/Companion/CompanionInstaller.swift ../Words/Features/Study/Assistant/CardAssistant.swift ../Words/Features/Wordy/WordyDriver.swift ../Words/DesignSystem/ChatWindowPlacement.swift ../Words/Features/Study/StudyKeys.swift ../Words/Features/Association/PhotoPreparation.swift \
  ../Words/Features/Games/Dictation/DictationSession.swift \
  ../Words/Features/Library/WordRow.swift ../Words/Features/Library/LibraryTable.swift ../Words/App/Router.swift ../Words/App/AppSection.swift ../Words/Features/Home/HomeData.swift ../Words/Features/Statistics/StatisticsData.swift ../Words/DesignSystem/Palette.swift \
  SchedulerChecks.swift QueueChecks.swift PromptChecks.swift AssistantChecks.swift PracticeOptionChecks.swift KnownWordChecks.swift StreakChecks.swift LimitChecks.swift LibraryChecks.swift \
  DeckChecks.swift InsightsChecks.swift ActivityLayoutChecks.swift ImportChecks.swift PracticeChecks.swift \
  SessionChecks.swift SittingChecks.swift EndlessChecks.swift AudioChecks.swift AssociationChecks.swift AnkiChecks.swift GameChecks.swift GameShelfChecks.swift \
  PersistenceChecks.swift SavingChecks.swift WriteProblemChecks.swift StoreChecks.swift InboxChecks.swift RemovalChecks.swift ExchangeChecks.swift EntryFieldChecks.swift AIMarkChecks.swift BridgeChecks.swift BridgeAIChecks.swift KeySyncChecks.swift GeminiTierChecks.swift StudyWeekChecks.swift StudyTimeChecks.swift StudyReportChecks.swift LoudnessChecks.swift BrowserConnectionChecks.swift DictationChecks.swift SentenceChecks.swift RetentionChecks.swift LanguageChecks.swift GreetingChecks.swift IntroChecks.swift IntroPreludeChecks.swift StartChecks.swift SameLanguageChecks.swift AIChecks.swift ModelCatalogChecks.swift ModelDownloadChecks.swift APIFormatChecks.swift APIEngineChecks.swift ThinkingChecks.swift StudyMixChecks.swift FakeAPI.swift FakeAIEngine.swift WordyChecks.swift CardChatChecks.swift ChatChecks.swift MemoryChecks.swift WordyActionChecks.swift WordyReadChecks.swift WordyLaunchChecks.swift WordyApplyChecks.swift OneWordChecks.swift WordyTuningChecks.swift WordyPromptChecks.swift StringCatalogChecks.swift LargeLibraryChecks.swift main.swift \
  -o "$BUILD/modelchecks"

# The String Catalog, compiled next to the binary: String(localized:) in the
# checks then reads the plural forms the app ships, not just the keys.
xcrun xcstringstool compile ../Words/Resources/Localizable.xcstrings --output-directory "$BUILD"

"$BUILD/modelchecks"

# Once more in a made-up language, "zz", in which every text of the catalog is
# wrapped in ‹ ›: the window's text changes there, and what a model is told
# must not — models are asked in English (DECISIONS 177).
mkdir "$BUILD/zz.lproj"
python3 -I - ../Words/Resources/Localizable.xcstrings "$BUILD/zz.lproj/Localizable.strings" <<'PSEUDO'
import json, plistlib, sys
strings = json.load(open(sys.argv[1], encoding="utf-8"))["strings"]
table = {}
for key, entry in strings.items():
    en = entry.get("localizations", {}).get("en", {})
    if "variations" in en or "substitutions" in en:
        continue  # plural forms stay English; the plain texts are enough to tell
    table[key] = "‹" + en.get("stringUnit", {}).get("value", key) + "›"
plistlib.dump(table, open(sys.argv[2], "wb"), fmt=plistlib.FMT_BINARY)
PSEUDO
WORDS_CHECKS_PSEUDO_LANGUAGE=1 "$BUILD/modelchecks" -AppleLanguages '(zz)'
