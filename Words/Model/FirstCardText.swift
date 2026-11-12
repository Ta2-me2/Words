import Foundation

/// The word "word" in every catalogue language, with everything a card can
/// carry. One row per code of `LanguageCatalog.codes`; the example is the same
/// sentence in every row, so another row's example is its translation.
nonisolated struct FirstCardText: Sendable {
    let term: String
    let gender: Gender?
    let transcription: String
    /// "I learn a new word every day."
    let example: String
    /// In this language, for a learner whose meanings are in it:
    /// "Every word you add becomes a card like this one."
    let note: String
    /// "A unit of language that has its own meaning." — the meaning when a
    /// language is explained in itself.
    let definition: String

    private init(_ term: String, _ gender: Gender?, _ transcription: String,
                 _ example: String, _ note: String, _ definition: String) {
        self.term = term
        self.gender = gender
        self.transcription = transcription
        self.example = example
        self.note = note
        self.definition = definition
    }

    static let table: [String: FirstCardText] = [
        "ar": FirstCardText("كلمة", .feminine, "/ˈka.li.ma/", "أتعلم كلمة جديدة كل يوم.", "كل كلمة تضيفها تصبح بطاقة مثل هذه.", "وحدة من اللغة لها معنى خاص بها."),
        "cs": FirstCardText("slovo", .neuter, "/ˈslovo/", "Každý den se naučím jedno nové slovo.", "Každé slovo, které přidáš, se stane kartičkou, jako je tahle.", "Jednotka jazyka, která má vlastní význam."),
        "da": FirstCardText("ord", .neuter, "/ˈoɐ̯ˀ/", "Jeg lærer et nyt ord hver dag.", "Hvert ord, du tilføjer, bliver et kort som dette.", "En enhed i sproget, der har sin egen betydning."),
        "de": FirstCardText("Wort", .neuter, "/vɔʁt/", "Ich lerne jeden Tag ein neues Wort.", "Jedes Wort, das du hinzufügst, wird zu einer Karte wie dieser.", "Eine Einheit der Sprache mit eigener Bedeutung."),
        "el": FirstCardText("λέξη", .feminine, "/ˈlek.si/", "Μαθαίνω μια νέα λέξη κάθε μέρα.", "Κάθε λέξη που προσθέτεις γίνεται μια κάρτα σαν αυτή.", "Μονάδα της γλώσσας με δική της σημασία."),
        "en": FirstCardText("word", nil, "/wɜːd/", "I learn a new word every day.", "Every word you add becomes a card like this one.", "A unit of language that has its own meaning."),
        "es": FirstCardText("palabra", .feminine, "/paˈla.βɾa/", "Aprendo una palabra nueva cada día.", "Cada palabra que añadas se convierte en una tarjeta como esta.", "Unidad de la lengua con significado propio."),
        "fi": FirstCardText("sana", nil, "/ˈsɑnɑ/", "Opin joka päivä yhden uuden sanan.", "Jokaisesta lisäämästäsi sanasta tulee tällainen kortti.", "Kielen yksikkö, jolla on oma merkityksensä."),
        "fr": FirstCardText("mot", .masculine, "/mo/", "J’apprends un nouveau mot chaque jour.", "Chaque mot que tu ajoutes devient une carte comme celle-ci.", "Unité de la langue qui a son propre sens."),
        "he": FirstCardText("מילה", .feminine, "/miˈla/", "אני לומד מילה חדשה בכל יום.", "כל מילה שתוסיף הופכת לכרטיס כמו זה.", "יחידה בשפה שיש לה משמעות משלה."),
        "hi": FirstCardText("शब्द", .masculine, "/ʃəbd/", "मैं हर दिन एक नया शब्द सीखता हूँ।", "आप जो भी शब्द जोड़ेंगे, वह ऐसा ही कार्ड बन जाएगा।", "भाषा की वह इकाई जिसका अपना अर्थ होता है।"),
        "hr": FirstCardText("riječ", .feminine, "/rîjeːtʃ/", "Svaki dan naučim jednu novu riječ.", "Svaka riječ koju dodaš postaje ovakva kartica.", "Jedinica jezika koja ima vlastito značenje."),
        "hu": FirstCardText("szó", nil, "/soː/", "Minden nap megtanulok egy új szót.", "Minden hozzáadott szóból ilyen kártya lesz.", "A nyelv önálló jelentéssel bíró egysége."),
        "id": FirstCardText("kata", nil, "/ˈkata/", "Saya belajar satu kata baru setiap hari.", "Setiap kata yang kamu tambahkan menjadi kartu seperti ini.", "Satuan bahasa yang memiliki makna sendiri."),
        "it": FirstCardText("parola", .feminine, "/paˈrɔːla/", "Ogni giorno imparo una parola nuova.", "Ogni parola che aggiungi diventa una carta come questa.", "Unità della lingua con un significato proprio."),
        "ja": FirstCardText("単語", nil, "tango", "毎日新しい単語をひとつ覚えます。", "追加した単語はすべて、このようなカードになります。", "意味を持つ言語の単位。"),
        "ka": FirstCardText("სიტყვა", nil, "/sitʼqʼva/", "ყოველდღე ერთ ახალ სიტყვას ვსწავლობ.", "ყოველი სიტყვა, რომელსაც დაამატებ, ასეთ ბარათად იქცევა.", "ენის ერთეული, რომელსაც საკუთარი მნიშვნელობა აქვს."),
        "kk": FirstCardText("сөз", nil, "/søz/", "Мен күн сайын бір жаңа сөз үйренемін.", "Сен қосқан әр сөз осындай карточкаға айналады.", "Өз мағынасы бар тіл бірлігі."),
        "ko": FirstCardText("단어", nil, "/ta.nʌ/", "나는 매일 새 단어를 하나 배워요.", "추가하는 단어는 모두 이런 카드가 돼요.", "그 자체로 뜻을 가진 언어의 단위."),
        "nb": FirstCardText("ord", .neuter, "/uːr/", "Jeg lærer et nytt ord hver dag.", "Hvert ord du legger til, blir et kort som dette.", "En enhet i språket som har sin egen betydning."),
        "nl": FirstCardText("woord", .neuter, "/ʋoːrt/", "Ik leer elke dag een nieuw woord.", "Elk woord dat je toevoegt, wordt een kaart zoals deze.", "Een eenheid van taal met een eigen betekenis."),
        "pl": FirstCardText("słowo", .neuter, "/ˈswɔ.vɔ/", "Codziennie uczę się jednego nowego słowa.", "Każde słowo, które dodasz, stanie się taką kartą.", "Jednostka języka, która ma własne znaczenie."),
        "pt": FirstCardText("palavra", .feminine, "/pɐˈla.vɾɐ/", "Aprendo uma palavra nova todos os dias.", "Cada palavra que você adicionar vira um cartão como este.", "Unidade da língua com significado próprio."),
        "ro": FirstCardText("cuvânt", .neuter, "/kuˈvɨnt/", "Învăț un cuvânt nou în fiecare zi.", "Fiecare cuvânt pe care îl adaugi devine un card ca acesta.", "Unitate a limbii care are un sens propriu."),
        "ru": FirstCardText("слово", .neuter, "/ˈslovə/", "Каждый день я учу одно новое слово.", "Каждое слово, которое ты добавишь, станет такой карточкой.", "Единица языка, у которой есть своё значение."),
        "sv": FirstCardText("ord", .neuter, "/uːɖ/", "Jag lär mig ett nytt ord varje dag.", "Varje ord du lägger till blir ett kort som det här.", "En enhet i språket som har en egen betydelse."),
        "th": FirstCardText("คำ", nil, "/kʰam/", "ฉันเรียนคำใหม่หนึ่งคำทุกวัน", "ทุกคำที่คุณเพิ่มจะกลายเป็นการ์ดแบบนี้", "หน่วยของภาษาที่มีความหมายในตัวเอง"),
        "tr": FirstCardText("kelime", nil, "/ce.liˈme/", "Her gün yeni bir kelime öğreniyorum.", "Eklediğin her kelime böyle bir karta dönüşür.", "Kendi anlamı olan dil birimi."),
        "uk": FirstCardText("слово", .neuter, "/ˈslɔwɔ/", "Щодня я вивчаю одне нове слово.", "Кожне слово, яке ти додаси, стане такою карткою.", "Одиниця мови, що має власне значення."),
        "vi": FirstCardText("từ", nil, "/tɨ˨˩/", "Mỗi ngày tôi học một từ mới.", "Mỗi từ bạn thêm vào sẽ thành một thẻ như thế này.", "Đơn vị của ngôn ngữ có nghĩa riêng."),
        "zh": FirstCardText("词", nil, "cí", "我每天学一个新词。", "你添加的每个词都会变成这样的卡片。", "有独立意义的语言单位。"),
    ]
}
