# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Words — приложение macOS для изучения слов: интервальные повторения (FSRS), колоды, свой компаньон на MLX, игры. Одна библиотека — один JSON-файл на диске, без аккаунта и сервера. Цель — открытый проект, которым пользуются другие люди; App Store позже (DECISIONS п. 15). Общение и документы в `docs/` — по-русски. README, ARCHITECTURE.md, комментарии в коде и сообщения коммитов — по-английски, как было (репозиторий публичный).

Рядом живёт расширение Chrome **Words EX** (`../Words EX`): оно отдаёт в Words слова из сериалов файлом `.wordspack`, а с блока «Мост» — напрямую.

## Документы

ROADMAP, AUDIT, AUDIT-PLAN, DESIGN-REVIEW и DESIGN-REVIEW-PLAN — только на диске, не в git (DECISIONS п. 229): правим как обычно, в коммиты они не попадают.

- [docs/IDEA.md](docs/IDEA.md) — замысел следующей версии словами пользователя. Не редактировать: это исходник, спека пишется по нему.
- [docs/SPEC.md](docs/SPEC.md) — что строим: сценарии С1…, функции F1… (номера постоянные), данные, форматы, открытые вопросы, следующая версия (§8).
- [docs/ROADMAP.md](docs/ROADMAP.md) — этапы и «Статус»: какой этап текущий.
- [docs/DECISIONS.md](docs/DECISIONS.md) — решения с причинами и датами.
- [docs/WORDY.md](docs/WORDY.md) — образ Wordy: тело картинкой, глаза и движение кодом; пробное окно и инструменты — `Spikes/WordySpike`.
- [docs/AUDIT.md](docs/AUDIT.md) — аудит кода 2.0: находки A-001… с важностью и этапом исправления, решения в коде R-001…. Формат проверяет `python3 Scripts/audit-check.py`; план обхода — [docs/AUDIT-PLAN.md](docs/AUDIT-PLAN.md).
- [docs/DESIGN-REVIEW.md](docs/DESIGN-REVIEW.md) — дизайн-ревью 2.0 (этап 25h): карта экранов, инвентарь дизайн-системы, находки Д-001… по `../DESIGNER.md`. План по сессиям — [docs/DESIGN-REVIEW-PLAN.md](docs/DESIGN-REVIEW-PLAN.md); тестовые библиотеки — `build/design-review/make-libraries.sh`.
- [ARCHITECTURE.md](ARCHITECTURE.md) — подробное устройство приложения (по-английски, публичное). Меняется вместе с кодом.
- Контракт моста с Words EX — `../Words EX/docs/BRIDGE.md`. Он общий для двух проектов и лежит только там.
- Формат `.wordspack` для Words EX — `../Words EX/docs/WORDS-APP-CHANGES.md` (поля `kind`, `source`, правило дублей).

## Правила работы

- **Перед задачей:** найди её этап в ROADMAP, прочитай его («Входит», «Готово, когда») и разделы спеки из его заголовка. Одна сессия — один этап.
- **После задачи:**
  1. `Tests/run.sh` зелёный; если менялись экраны или цель приложения — ещё сборка `xcodebuild` (ниже).
  2. В ROADMAP отметь этап в «Статусе» и сдвинь «Текущий этап». Итоги спайков — в «Итоги спайков».
  3. Новое решение, соглашение или поле формата — запись в DECISIONS с причиной и датой. Меняет спеку — поправь и SPEC. Меняет устройство — поправь ARCHITECTURE.md (по-английски).
  4. Новая функция — новый номер F в SPEC §3; номера не переиспользуются.
  5. Правка контракта моста или формата пакета — только по согласованию с пользователем, запись в DECISIONS обоих проектов.
- Пункты «Проверка: вручную» (окно приложения, звук, связка с браузером) проверяет пользователь. Этап не отмечать, пока он не подтвердил.
- Код Words EX из этой папки не правим. Нужна правка там — пишем, что именно, в ROADMAP Words EX (блок «М») или говорим пользователю.

## Команды

```bash
Tests/run.sh   # 4700+ проверок модели, планировщика, хранилища, импорта, экспорта и моста; без окна, около минуты
swift test --package-path Packages/WordFallSDK   # 28 проверок игры WordFall, около 70 с; не входят в Tests/run.sh. Код SDK не правим — запускать, когда меняется игра или её обвязка (Features/Games, GameStorage)
xcodebuild -project Words.xcodeproj -scheme Words -configuration Debug \
  -derivedDataPath build -skipPackagePluginValidation -skipMacroValidation build
xcodebuild -downloadComponent MetalToolchain   # если сборка падает на 'metal' (или Xcode → Settings → Components; если не скачивается — обход в DECISIONS п. 230)
rm -rf build                                   # копия, которой пользуется пользователь, — build/Build/Products/Debug/Words.app, на неё смотрит мост; без нужды не удалять. Если падает на 'SwiftSyntax' после смены Xcode/SDK: кэш со старым prebuilt (DECISIONS п. 45)
Scripts/make-dmg.sh                            # образ диска для релиза; перед ним поднять MARKETING_VERSION и CURRENT_PROJECT_VERSION
Scripts/dmg/layout.sh                          # раскладка окна образа (Scripts/dmg/DS_Store) — только после правки фона или window.applescript; открывает Finder (DECISIONS п. 234)
Scripts/make-appcast.sh ВЕРСИЯ                 # лента обновлений dist/appcast.xml; к релизу прикладываются образ и она, тег = версия без «v» (DECISIONS п. 233, ../App Update Recipe.md)
swift test --package-path Packages/AppUpdates   # проверки движка обновлений, секунды
python3 Scripts/audit-check.py                  # формат docs/AUDIT.md и связь с ROADMAP
python3 -I Scripts/strings-check.py             # после сборки: тексты интерфейса не идут мимо String Catalog; selftest — фикстуры проверки
python3 -I Scripts/bridge-ask.py status        # мост: ask / chat / status / hello через words-bridge, как из браузера (WORDS_DATA_FOLDER — своя папка; ask будит Words)
python3 -I Scripts/bridge-bench.py selftest    # стенд перевода серии через мост (этап 23b): run СЕРИЯ.srt --engine ID / report ПАПКИ; серия в репозиторий не кладётся
Scripts/make-big-library.sh                    # большая библиотека для профилирования (этап 25c): build/big-library (20 000+ слов, 100 000+ ответов) и build/big-library-anki.apkg (50 000 заметок); около минуты
python3 -I Scripts/profile-bursts.py ТРАССА.trace  # где главный поток был занят без перерыва (Time Profiler, xctrace); --at СЕКУНДА --app all --under КАДР — разбор одного места
```

- Новый файл проверок подключается в `Tests/run.sh` и `Tests/main.swift`.
- Тексты интерфейса — в `Words/Resources/Localizable.xcstrings` (DECISIONS п. 177): ключи дописывает `xcodebuild -exportLocalizations -project Words.xcodeproj -scheme Words -localizationPath <папка> -exportLanguage en`; тексты для моделей — английские и мимо каталога.
- Своя библиотека для опытов: переменная `WORDS_DATA_FOLDER` (папка вместо `~/Library/Application Support/Words`). Настоящую библиотеку пользователя в опытах не трогать.
- Words EX проверяет пакеты настоящим кодом Words: `npm run wordspack:probe` в `../Words EX` собирает `Model/` и `Exchange/` отсюда. Ломающая правка в них ломает и его.

## Стек

- macOS 26, Xcode 27, Swift 6.4: строгая конкурентность, `MainActor` по умолчанию.
- SwiftUI; RealityKit, PencilKit, Apple Intelligence; MLX через `Packages/WordsCompanion`; обновления — Sparkle через `Packages/AppUpdates`; игра — `Packages/WordFallSDK`.
- Без песочницы, подпись ad hoc, аккаунт разработчика не нужен.

## Правила кода

- Зависимости — в одну сторону: `Features`/`App` → `AI` (движки и выбор движка) → `Model`; `Features`/`App` → `Persistence` → `Anki`, `Exchange`, `Model`, `Scheduling`; `Model` и `Scheduling` знают только Foundation и стандартную библиотеку Swift (в том числе `Synchronization`), но не окна и не платформенные службы. Поэтому весь цикл обучения проверяется без окна.
- Библиотека — `Library.json` (`LibraryLocation`), пишется атомарно через временный файл. `LibraryStore` держит единственную копию в памяти. **Писатель библиотеки — только приложение**: посредник моста её только читает, а пакеты кладёт в `Inbox`.
- Формат библиотеки растёт через `Library.currentFormatVersion` с переводом старых файлов при чтении. Формат пакета `WordsPackage.currentFormat` = 1; новые поля — необязательные, незнакомые значения не должны отклонять файл.
- Медиа пишутся раньше слов: ни одна запись не указывает на файл, которого нет.

## При компакте контекста

Сохраняй:
- текущий этап ROADMAP (номер и название) и что из его «Готово, когда» уже выполнено, а что нет;
- список изменённых и созданных файлов в этой сессии;
- команды проверок и их последний результат;
- ручные проверки, которые ждут подтверждения пользователя.
