# Words — роадмап

> Основа — [SPEC.md](SPEC.md), решения — [DECISIONS.md](DECISIONS.md). Заведён 04.11.2026: раньше работа шла без роадмапа (история — в git и ARCHITECTURE.md).

## Статус

Текущий этап: **Мост 3** — код и проверки готовы, ждёт ручной проверки (см. «Итоги спайков → Мост 3»). Этап 0 закоммитили.

- [~] 0. Правки импорта для Words EX — код и проверки готовы, закоммичены 04.11.2026; ждёт ручной проверки (источник-ссылка открывает браузер)
- [ ] Мост ([`../Words EX/docs/BRIDGE.md`](../../Words%20EX/docs/BRIDGE.md))
  - [~] Мост 1. Спайк — код, скрипт и проверки готовы (04.11.2026); ждёт ручной проверки с браузером (см. «Итоги спайков»)
  - [~] Мост 2. Посредник и «Подключить браузер» — код и проверки готовы (04.11.2026); ждёт ручной проверки (см. «Итоги спайков → Мост 2»)
  - [~] Мост 3. `Inbox`: тихий импорт — код и проверки готовы (04.11.2026); ждёт ручной проверки (см. «Итоги спайков → Мост 3»)
  - [ ] Мост 4. Живая проверка вместе с Words EX

## Как работать

- Один этап — одна сессия. В начале читаем этап, его разделы спеки и, для моста, `../Words EX/docs/BRIDGE.md`.
- «Готово» включает зелёный `Tests/run.sh`; если менялось приложение — сборку `xcodebuild`.
- **Проверка: авто** — агент проверяет сам. **Проверка: вручную** — пользователь: окно, звук, связка с браузером.
- Этап не влезает в сессию — делим на «Na» и «Nb» здесь же.
- Этапы моста идут парами с блоком «М» в `../Words EX/docs/ROADMAP.md`: Words EX не правит код Words, Words не правит код Words EX.

---

## Этапы

### Этап 0. Правки импорта для Words EX
*Спека: §4. Задание: `../Words EX/docs/WORDS-APP-CHANGES.md`.*

**Входит:** `kind: "phrase"` (реплика не в играх и не в «нет примера»), `source` (подпись и ссылка на карточке, поиск по подписи), дубль дополняется, а не пропускается (`PackageImport.EntryUpdate`).

**Готово, когда:** проверки из задания зелёные; пакеты Words EX (`npm run wordspack:probe` в `../Words EX`) читаются, повторный импорт ничего не добавляет; вручную — источник-ссылка открывает браузер.

**Проверка:** авто + вручную.

- **Сделано (до 04.11.2026):** все три правки и проверки в `Tests/ExchangeChecks.swift`, `Tests/StoreChecks.swift`; ARCHITECTURE.md дополнен. Words EX подтвердил импорт своими пакетами 02.11.2026 (его DECISIONS п. 155). **Осталось:** закоммитить (по правке на коммит, сообщения по-английски) и прогнать `Tests/run.sh`.

### Блок «Мост»
*Спека: §3, §5. Контракт: `../Words EX/docs/BRIDGE.md`.*

**Зачем (решение пользователя 04.11.2026).** Words EX — продолжение Words. Слова, добавленные в Words, сразу подсвечены в субтитрах; слова, отмеченные в серии, сами оказываются в колоде сериала. Без файлов и кнопок импорта.

### Мост 1. Спайк
*Пара: этап М1 Words EX. BRIDGE.md, «Вопросы спайка».*

**Цель.** Узнать, работает ли Native Messaging с посредником внутри `Words.app`.

**Входит:**
- Черновой `words-bridge`: исполняемый файл командной строки на Swift, читает stdin/stdout по протоколу Native Messaging; `hello`, `snapshot` (только чтение `Library.json`), `push` (запись в `Inbox` через `.tmp` и переименование).
- Скрипт, который кладёт посредника в собранный `Words.app/Contents/MacOS/` и ставит файл-разрешение для Chrome.
- Ответы на вопросы спайка вместе с сессией М1 Words EX: закрытый Words, Dia, Chromium для E2E, подпись ad hoc, размер `snapshot` на большой библиотеке.

**Готово, когда:** результаты записаны в «Итоги спайков» здесь и в Words EX; решено, идёт ли мост дальше сейчас или после v1 Words EX.

**Проверка:** вручную.

### Мост 2. Посредник и «Подключить браузер»
*Спека: §5.*

**Входит:**
- Посредник — цель в `Words.xcodeproj`, собирается в `Contents/MacOS/words-bridge` и подписывается вместе с приложением. Код чтения и протокола — без SwiftUI, чтобы его проверял `Tests/run.sh`.
- `snapshot` по контракту: профили `en → ru`, их колоды и записи (`profileID`, `deckID`, `term`, `kind`); `changedAt` — время изменения `Library.json`. Нет библиотеки — `no-library`.
- Settings → General: «Подключить браузер» — ставит файлы-разрешения в папки найденных браузеров (Chrome, Dia — по итогам спайка), показывает, где стоит. При запуске приложения — обновить `path`, если Words переехал.

**Готово, когда:**
- Проверки: кадрирование сообщений (длина + JSON), `hello`, `snapshot` на библиотеке-образце (только `en → ru`), `push` пишет атомарно и отклоняет не-zip и > 60 МБ, незнакомое `v` — `version`.
- Вручную: dev-кнопка Words EX проходит `hello`, `snapshot`, `push` с закрытым Words.

**Проверка:** авто + вручную.

### Мост 3. `Inbox`: тихий импорт
*Спека: §3, §4, §5.*

**Входит:**
- `LibraryStore` забирает пакеты из `Inbox/` по одному, по имени файла: при запуске (после чтения библиотеки) и по слежению за папкой (`DispatchSource`), пока приложение открыто.
- Импорт тот же, что у From Words (`PackageImport`), без окна: колоды из пакета, профиль по `learningCode`/`nativeCode`, дубли дополняются.
- Успех — файл удалён; ошибка — `Inbox/Failed/` и одна строка на Home с причиной и кнопкой «Показать в Finder».

**Готово, когда:**
- Проверки: два пакета подряд — оба импортированы по порядку; тот же пакет дважды — второй ничего не добавляет; битый — в `Failed`, библиотека цела; пакет пришёл, пока шла запись библиотеки, — не потерян.
- Вручную: `push` из Words EX при открытом и при закрытом Words — слова в колоде серии.

**Проверка:** авто + вручную.

### Мост 4. Живая проверка вместе с Words EX
*Пара: этап М5 Words EX — там сценарий целиком (пустые Words и расширение, 10 слов в обе стороны, серия на 35 слов, закрытый Words, Dia).*

**Проверка:** вручную.

---

## Итоги спайков

### Мост 1 (04.11.2026, сторона Words; авто готово, ручное ждёт)

**Сделано.** Этап 0 закоммитили (одним коммитом: три правки сплетены в `Entry.swift`, `PackageImport.swift` и тестах, по одной их не разрезать). Посредник:
- `Words/Bridge/BridgeFrame.swift` — кадры (4 байта длины в порядке машины + JSON; отказ от кадра > 96 МБ, ответ > 1 МБ заменяется ошибкой `too-big`);
- `Words/Bridge/BridgeHandler.swift` — `hello`, `snapshot`, `push` по BRIDGE.md, сверено с `tools/fake-bridge/handle.ts` (те же коды и условия). Только Foundation + `ZipArchive`; `Library.json` читается своими маленькими `Decodable`, а не `Library` приложения — посредник переживает смену формата, пока на месте эти ключи;
- `Bridge/main.swift` — цикл stdin→stdout, в stdout только кадры, версия Words — из `Info.plist` рядом;
- `Tests/BridgeChecks.swift` (29 проверок, в `Tests/run.sh`): кадры по байту, `hello`, `snapshot` на образце (только `en → ru`, ровно ключи `KnownPack`), `push` (байт в байт, без `.tmp`, не-zip, не-base64, > 60 МБ, нет `words.json`), `version`, `bad-request`, `no-library`, нечитаемый файл (`io`), слишком большой снимок. `Tests/run.sh` зелёный (1993 строки вывода, `all checks passed`), `xcodebuild` Debug — `BUILD SUCCEEDED`.
- `Scripts/install-bridge.sh [--app PATH] [--hosts-dir DIR]…` — собирает `words-bridge` в `Words.app/Contents/MacOS/`, переподписывает приложение ad hoc (`codesign --deep`, проверка `--strict` проходит), пишет `com.words.bridge.json` с абсолютным `path`. По умолчанию — папка Chrome; Dia — через `--hosts-dir`.
- `Scripts/bridge-call.py` — ручной клиент: `hello` / `snapshot` / `push PACK` / `raw JSON` (кадрирует как браузер, печатает ответ).

**Проверено руками через stdin** (на временной библиотеке `WORDS_DATA_FOLDER`, не на настоящей): `no-library` без файла; `hello` (`words: 1.1.0`, `changedAt` в UTC до секунды); `snapshot` — профили/колоды/записи, de-профиль отфильтрован, `kind: phrase` на месте; `push` — `<uuid>.wordspack` в `Inbox`, не-zip → `bad-request`; `v: 2` → `version`. Запуск посредника и ответ на `hello` — ≈ 30 мс (локально, не из браузера).

**Что получилось по вопросам спайка (только то, что видно без браузера).**
- Q5, размер: запись в `snapshot` ≈ 130 байт (два UUID по 36 + слово), так что 1 МБ — это ≈ 7 000 записей `en → ru`; при 20 000 посредник отвечает `too-big`, а не обрывает канал (проверка). Для библиотеки 5 000 слов хватает; **если нужно больше — страницы (`cursor`/`next`) в Мост 2**. Расширение этой ошибки пока не знает: сказать в М1b.
- Q6, подпись: приложение остаётся `Signature=adhoc`, `codesign --verify --deep --strict` проходит после добавления файла. Карантина у локальной сборки нет; для копии из DMG (скачанной) Gatekeeper может отказать посреднику — проверить в М1b.
- Q1 (запуск Chrome при закрытом Words), Q2 (Dia), Q3 (Chromium Playwright), Q4 — **не проверены**: нужен браузер, это М1b вместе с пользователем.

**Не сделано / на заметку.**
- `snapshot` отдаёт `decks {id, name}` без `parentID`: контракт его не знает. Колода «Сериал › S01E02» приходит как есть из поля `name`.
- ~~Посредник не входит в `Words.xcodeproj`~~ — исправлено в Мост 2 (см. ниже).
- Проверка `.wordspack` — только «zip с `words.json`». Битый `words.json` поймает импорт Words (Мост 3, `Inbox/Failed`).
- `Inbox` пока никто не разбирает (Мост 3): пакеты пробы копятся, удалить руками.

**Ручная проверка (вместе с М1b Words EX), по шагам.**
1. Собрать приложение и поставить посредника в Chrome:
```bash
xcodebuild -project Words.xcodeproj -scheme Words -configuration Debug -derivedDataPath build -skipPackagePluginValidation -skipMacroValidation build
Scripts/install-bridge.sh
```
2. Проверить посредника без браузера (настоящая библиотека только читается; `push` положит файл в её `Inbox`, поэтому для него — временная папка):
```bash
B="build/Build/Products/Debug/Words.app/Contents/MacOS/words-bridge"
Scripts/bridge-call.py "$B" hello
Scripts/bridge-call.py "$B" snapshot
WORDS_DATA_FOLDER=/tmp/words-probe Scripts/bridge-call.py "$B" hello   # no-library
```
3. Закрыть Words (`pkill -x Words`), в Chrome: «Настройки» → «Мост к Words (dev)» → `hello`, `snapshot`, `push`. Записать время первого и повторного `hello`; число слов и выражений в `snapshot` сверить с импортом файлом (этап 24). Вопросы 1, 4, 5.
4. `push`: файл появился в `~/Library/Application Support/Words/Inbox/`. Удалить его руками (Мост 3 ещё не готов).
5. Dia: найти её папку `NativeMessagingHosts` (кандидат — `~/Library/Application Support/Dia/User Data/NativeMessagingHosts`, это догадка), поставить: `Scripts/install-bridge.sh --hosts-dir "<папка>"`, повторить шаг 3. Записать, работает ли вообще (вопрос 2).
6. Playwright Chromium (`--user-data-dir`): по М1a файл ищется в `<user-data-dir>/NativeMessagingHosts/` — поставить туда тем же `--hosts-dir` (вопрос 3).
7. Gatekeeper (вопрос 6): то же из копии из DMG (`Scripts/make-dmg.sh`, поставить в `/Applications`, скрипт с `--app /Applications/Words.app`) — запустится ли посредник из браузера с карантином.
8. После проверок: удалить `com.words.bridge.json` из папок, которые не нужны дальше.

Этап **не закрыт**: ждёт ручной проверки и решения, идёт ли мост дальше сейчас или после v1 Words EX.

### Мост 2 (04.11.2026; авто готово, ручное ждёт)

**Сделано.**
- Цель `words-bridge` (tool) в `Words.xcodeproj`: `Bridge/main.swift` + `BridgeFrame`, `BridgeHandler`, `ZipArchive`, `LibraryLocation` (те же файлы, что в `Tests/run.sh`). Приложение зависит от неё и копирует в `Contents/MacOS/` (фаза «Copy Bridge», подпись при копировании). После обычного `xcodebuild` посредник на месте, `codesign --verify --deep --strict` проходит, `Scripts/bridge-call.py … hello` отвечает.
- `Words/Bridge/BrowserConnection.swift` — файл-разрешение (содержимое, пути, состояние, подключить/отключить/обновить `path`), только Foundation; Chrome `…/Google/Chrome/NativeMessagingHosts/`, Dia `…/Dia/User Data/NativeMessagingHosts/`. Браузер «найден», если есть его папка данных. `Tests/BrowserConnectionChecks.swift` — 17 проверок.
- Settings → General → «Browser»: статус каждого браузера, «Connect Browser» (ставит во все найденные), «Disconnect», «Show in Finder». При запуске `BrowserConnection.refresh` переписывает файл только там, где он уже был и не совпадает (Words переехал); неподключённые браузеры не трогает.
- `Scripts/install-bridge.sh` свёрнут до записи файла-разрешения для ручных случаев (Playwright Chromium: `--hosts-dir`); не собирает и не подписывает.
- `too-big` по-русски: «Библиотека слишком велика для браузера: ответ больше 1 МБ. Постраничной выдачи пока нет».

**Не сделано.** Страницы `snapshot` (`cursor`/`next`) — **решить с пользователем до релиза**: Chrome режет ответ ≈ 1 МБ (≈ 8 000 записей), у пользователя 3291 (388 КБ). Контракт BRIDGE.md не менялся. Копия из DMG с карантином (Gatekeeper) не проверена.

**Ручная проверка (пользователь).**
1. `xcodebuild …` (строка в CLAUDE.md), запустить `build/Build/Products/Debug/Words.app`.
2. Words → Settings → General → «Browser»: Chrome и Dia в списке; «Connect Browser» → оба «Connected».
3. `ls ~/Library/Application\ Support/Google/Chrome/NativeMessagingHosts/ "$HOME/Library/Application Support/Dia/User Data/NativeMessagingHosts/"` — `com.words.bridge.json` в обеих.
4. `Scripts/bridge-call.py build/Build/Products/Debug/Words.app/Contents/MacOS/words-bridge hello`.
5. Закрыть Words (`pkill -x Words`), перезапустить браузер, Words EX: «Настройки» → «Мост к Words (dev)» → `hello`, `snapshot`, `push` (файл в `~/Library/Application Support/Words/Inbox/`, удалить руками до Мост 3).
6. Переезд: `cp -R build/Build/Products/Debug/Words.app /tmp/Words.app`, запустить копию, закрыть; в файле-разрешении `path` указывает на `/tmp/Words.app/…`. Затем запустить исходную — `path` вернулся.
7. «Disconnect» убирает файлы; чужие файлы в папке остаются.

### Мост 3 (04.11.2026; авто готово, ручное ждёт)

**Сделано.**
- `LibraryStore.watchInbox()` — после чтения библиотеки забирает всё из `Inbox/` и следит за папкой (`FolderWatcher`, `DispatchSource` на запись/переименование). Запускается в `RootView` последним (окно не ждёт пакетов) и после повторной загрузки. Библиотека не прочиталась — `Inbox` не трогается.
- Пакет: `WordsPackage` → `PackageImport.plan` с назначениями как у From Words (`suggestedDestination`: та же пара языков или новый профиль) → `importPackage` → `saveNow`. Файл удаляется, только когда сохранение прошло; иначе остаётся до следующего раза (повтор ничего не добавит). По одному, по имени файла; `.tmp` не трогаются.
- Сохранения теперь строго по очереди (`writing` в `LibraryStore`), импорт ждёт текущую запись. Просьба собрать во время прохода не теряется: проход смотрит в папку ещё раз.
- Не открылся (или в нём нет ни слов, ни колод) — `Inbox/Failed/` (имя не перезаписывается: `… 2.wordspack`), библиотека цела, на Home над «Today» строка «A package from the browser didn’t open: …» с «Show in Finder» и крестиком. Интерфейс Words английский, поэтому текст контракта переведён по смыслу (DECISIONS п. 12).
- `Tests/InboxChecks.swift` — 38 проверок: два пакета подряд по порядку (один профиль, колоды «Severance › S01E03/S01E04», дубль один), слова на диске; тот же пакет дважды — ничего нового, файл удалён; битый — в `Failed`, `Library.json` байт в байт, пакет за ним всё равно импортирован, второй битый с тем же именем не затирает первый; `.tmp` не тронут; пакет во время медленной записи и ещё один во время импорта — оба на месте, записи не пересекаются; слежение за папкой само забирает пакет; нечитаемая библиотека — пакеты ждут. `Tests/run.sh` зелёный (3 прогона подряд), `xcodebuild` Debug — `BUILD SUCCEEDED`.
- На образцах Words EX (`npm run wordspack:sample`, 5 пакетов) в `WORDS_DATA_FOLDER` во временной папке: собранный Words при запуске забрал все пять (профиль English en → ru, 24 записи, колоды «Friends › S02E05», «Severance › S01E03», «Heat» и их «· на слух»), битый файл — в `Failed`, `.tmp` на месте; повторный `Heat` через слежение удалён, записей не прибавилось.

**Не сделано / на заметку.**
- Строка на Home видна только на Home и только до закрытия или перезапуска; старые файлы в `Failed/` после перезапуска не показываются.
- Успешный импорт ничего не сообщает — слова просто в колоде (так в контракте).
- Пакет читается и планируется в главном потоке, как в From Words; для пакета на 60 МБ возможна короткая пауза окна. Не мерили.
- `Inbox/Failed/` никто не чистит.

**Ручная проверка (пользователь).**
1. `xcodebuild …` (строка в CLAUDE.md); в Settings → General → «Browser» браузер подключён (Мост 2).
2. Words открыт: в Words EX отправить слово (`push`, dev-кнопка «Мост к Words (dev)» или «+» после М4) — через секунду-две слово в колоде серии, `~/Library/Application Support/Words/Inbox/` пуст.
3. Закрыть Words (`pkill -x Words`), снова `push` — файл лежит в `Inbox/`. Запустить Words — слово в колоде, `Inbox/` пуст.
4. Тот же `push` ещё раз — слов не прибавилось.
5. Битый пакет: `echo x > ~/Library/Application\ Support/Words/Inbox/broken.wordspack` при открытом Words — на Home строка «A package from the browser didn’t open: …»; «Show in Finder» открывает `Inbox/Failed/broken.wordspack`; крестик убирает строку. Файл из `Failed/` удалить руками.
