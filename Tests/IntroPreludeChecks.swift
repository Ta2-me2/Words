import Foundation

/// The first seconds of a first launch (F50): Wordy's way from behind the
/// corner to the middle, the outline the sparks draw, the typing and the
/// sounds. Nothing here needs a screen or a speaker.
func checkIntroPrelude() {
    section("Intro prelude — the timeline")

    let T = PreludeTimeline.self
    let phases = PreludePhase.allCases
    check("the phases start in order",
          zip(phases, phases.dropFirst()).allSatisfy { T.start(of: $0) < T.start(of: $1) })
    check("the prelude is under ten seconds", T.total < 10)
    check("every phase is found at its own start", phases.allSatisfy { T.phase(at: T.start(of: $0)) == $0 })
    check("just before a phase is still the one before",
          T.phase(at: T.start(of: .jumping) - 0.001) == .rejoicing)
    check("after the end it is over", T.phase(at: T.total + 5) == .over)
    check("progress is 0 before a phase and 1 after",
          T.progress(of: .tracing, at: 0) == 0 && T.progress(of: .tracing, at: T.total) == 1)
    check("a skip goes to the hand-off, never back",
          T.skipped(from: 1) == T.start(of: .handingOff) && T.skipped(from: T.total) == T.total)
    check("it peeks looking into the screen, is glad, and draws talking",
          PreludePhase.peeking.wordy == .thinking && PreludePhase.rejoicing.wordy == .happy
          && PreludePhase.tracing.wordy == .talking)
    check("it is at rest when the window takes over: the window's Wordy is",
          PreludePhase.handingOff.wordy == .rest)

    section("Intro prelude — Wordy's moves")

    let screen = PlaneRect(x: 0, y: 25, width: 1512, height: 920)
    let target = PlanePoint(x: 756, y: 470)
    let moves = PreludeMoves(screen: screen, to: target, size: 170)
    let start = moves.frame(at: 0)
    check("it starts out of sight past the right edge",
          Double(start.point.x) - 170 * PreludeMoves.cornerScale / 2 > Double(screen.maxX))
    let peek = moves.frame(at: T.end(of: .peeking) - 0.01)
    check("peeking, part of it is past the edge and part on the screen",
          Double(peek.point.x) - 68 < Double(screen.maxX) && Double(peek.point.x) + 68 > Double(screen.maxX))
    check("it peeks by the top corner", Double(peek.point.y) < Double(screen.minY) + 200)
    check("it leans out from behind the edge", peek.lean < 0)
    let perch = moves.frame(at: T.start(of: .rejoicing) + 0.1)
    check("out from behind the corner, the whole of it is on the screen",
          Double(perch.point.x) + 170 * PreludeMoves.cornerScale * 0.55 < Double(screen.maxX))
    let hop = moves.frame(at: (T.start(of: .hoppingOut) + T.end(of: .hoppingOut)) / 2)
    check("the hop out goes up before it comes down", hop.point.y < perch.point.y)
    let air = moves.frame(at: T.start(of: .jumping) + (T.end(of: .jumping) - T.start(of: .jumping)) * 0.4)
    check("the jump goes higher than where it took off from", air.point.y < perch.point.y)
    let landed = moves.frame(at: T.start(of: .tracing))
    check("it lands exactly where the window's Wordy stands",
          landed.point == target && landed.scale == 1 && landed.squash == 0)
    check("it grows to its size in the window only during the jump",
          perch.scale == PreludeMoves.cornerScale && air.scale > perch.scale && air.scale < 1)
    var smooth = true
    var previous = moves.frame(at: T.start(of: .jumping))
    for step in 1 ... 200 {
        let t = T.start(of: .jumping) + Double(step) * (T.end(of: .jumping) - T.start(of: .jumping)) / 200
        let now = moves.frame(at: t)
        if hypot(Double(now.point.x - previous.point.x), Double(now.point.y - previous.point.y)) > 40 { smooth = false }
        previous = now
    }
    check("no jumps within the jump: under 40 pt between frames 1/200 apart", smooth)
    var joined = true
    for phase in phases.dropFirst() where phase < .tracing {
        let edge = T.start(of: phase)
        let a = moves.frame(at: edge - 0.0005), b = moves.frame(at: edge)
        if hypot(Double(a.point.x - b.point.x), Double(a.point.y - b.point.y)) > 3 { joined = false }
    }
    check("one phase hands its place on to the next without a jump", joined)

    section("Intro prelude — the marks round Wordy")

    let marks = PreludeMark.all
    let questions = marks.filter { $0.kind == .question }
    let exclamations = marks.filter { $0.kind == .exclamation }
    check("several of each, not one", questions.count >= 3 && exclamations.count >= 3)
    check("they come one after another",
          zip(questions, questions.dropFirst()).allSatisfy { $0.appears < $1.appears }
          && zip(exclamations, exclamations.dropFirst()).allSatisfy { $0.appears < $1.appears })
    check("quickly: each kind is all there within a second",
          (questions.last!.appears - questions.first!.appears) < 1
          && (exclamations.last!.appears - exclamations.first!.appears) < 1)
    check("question marks while it peeks, gone when it notices",
          questions.allSatisfy { T.phase(at: $0.appears) == .peeking && $0.look(at: T.start(of: .noticing) + PreludeMark.going + 0.01) == nil })
    check("exclamation marks when it notices, gone before it is glad",
          exclamations.allSatisfy { T.phase(at: $0.appears) == .noticing && $0.look(at: T.start(of: .rejoicing) + 0.01) == nil })
    check("they stand on the screen side of it, not past the edge",
          marks.allSatisfy { $0.offset(wordySize: 136).x <= 1 })
    check("they stand round it, not on it", marks.allSatisfy {
        let o = $0.offset(wordySize: 136); return hypot(Double(o.x), Double(o.y)) > 136 * 0.55 })
    let popping = questions[0]
    let peak = (0 ... 24).compactMap { popping.look(at: popping.appears + Double($0) * 0.01)?.scale }.max() ?? 0
    check("a mark pops up past its size and settles back to it",
          peak > 1.15 && abs((popping.look(at: popping.appears + 0.5)?.scale ?? 0) - 1) < 0.001)
    check("nothing before a mark appears", popping.look(at: popping.appears - 0.01) == nil)

    section("Intro prelude — the outline")

    let outline = PreludeOutline(rect: PlaneRect(x: 236, y: 140, width: 1040, height: 680), radius: 16)
    check("both halves start at the middle of the top",
          outline.point(.right, at: 0) == PlanePoint(x: 756, y: 140) && outline.point(.left, at: 0) == PlanePoint(x: 756, y: 140))
    let rightEnd = outline.point(.right, at: 1), leftEnd = outline.point(.left, at: 1)
    check("both halves end at the middle of the bottom",
          abs(rightEnd.x - 756) < 0.01 && abs(rightEnd.y - 820) < 0.01
          && abs(leftEnd.x - 756) < 0.01 && abs(leftEnd.y - 820) < 0.01)
    check("the right half goes by the right edge", abs(outline.point(.right, at: 0.5).x - 1276) < 0.01)
    check("the left half goes by the left edge", abs(outline.point(.left, at: 0.5).x - 236) < 0.01)
    var onEdge = true
    for step in 0 ... 400 {
        let p = outline.point(.right, at: Double(step) / 400)
        let dx = max(outline.rect.minX + 16 - p.x, 0, p.x - (outline.rect.maxX - 16))
        let dy = max(outline.rect.minY + 16 - p.y, 0, p.y - (outline.rect.maxY - 16))
        let fromCorner = hypot(Double(dx), Double(dy))
        let onStraight = abs(p.x - outline.rect.maxX) < 0.01 || abs(p.y - outline.rect.minY) < 0.01
            || abs(p.y - outline.rect.maxY) < 0.01
        if !(onStraight || abs(fromCorner - 16) < 0.01) { onEdge = false }
    }
    check("every point is on the rounded rectangle", onEdge)
    check("the trail ends where the line has got to",
          outline.trail(.left, to: 0.3).last.map { hypot(Double($0.x - outline.point(.left, at: 0.3).x),
                                                         Double($0.y - outline.point(.left, at: 0.3).y)) < 0.01 } ?? false)
    check("nothing is drawn before the line starts", outline.trail(.right, to: 0).isEmpty)
    check("the line is drawn by the end of the tracing", T.traced(at: T.end(of: .tracing)) == 1)
    check("the line reaches each place when the clock says it does",
          [0.0, 0.25, 0.5, 0.9].allSatisfy { abs(T.traced(at: T.reaches($0)) - $0) < 0.0001 })

    section("Intro prelude — the sparks")

    let sparks = PreludeSpark.all()
    check("the sparks are the same every time", sparks == PreludeSpark.all())
    check("half go each way", sparks.filter { $0.side == .left }.count == sparks.count / 2)
    check("every spark leaves after the tracing has begun and lands before it ends",
          sparks.allSatisfy { $0.leaves >= T.start(of: .tracing) && $0.lands < T.end(of: .tracing) + 0.1 && $0.leaves < $0.lands })
    check("they cover the outline from top to bottom",
          (sparks.map(\.along).min() ?? 1) < 0.05 && (sparks.map(\.along).max() ?? 0) > 0.95)
    let wordy = target
    let spark = sparks[40]
    let landing = spark.place(at: spark.lands, from: wordy, wordySize: 170, outline: outline)
    check("a spark lands on its place on the outline",
          landing.map { $0.point == outline.point(spark.side, at: spark.along) } ?? false)
    check("a spark is gone a while after it lands",
          spark.place(at: spark.lands + PreludeSpark.glow + 0.01, from: wordy, wordySize: 170, outline: outline) == nil)
    let leaving = spark.place(at: spark.leaves, from: wordy, wordySize: 170, outline: outline)
    check("a spark leaves from inside Wordy",
          leaving.map { hypot(Double($0.point.x - wordy.x), Double($0.point.y - wordy.y)) < 85 } ?? false)

    section("Intro — typing Wordy's lines")

    check("nothing before the cloud has opened", IntroTyping.shown(title: 6, detail: 40, at: 0.1) == (0, 0))
    let titleDone = IntroTyping.lead + 6 / IntroTyping.titleRate
    check("the title first, the detail after a breath",
          IntroTyping.shown(title: 6, detail: 40, at: titleDone + 0.1) == (6, 0))
    check("all of it by the end",
          IntroTyping.shown(title: 6, detail: 40, at: IntroTyping.duration(title: 6, detail: 40) + 0.01) == (6, 40))
    check("a line without a detail ends with its title",
          IntroTyping.duration(title: 6, detail: 0) == titleDone)
    check("the first question is typed in about three seconds",
          (2 ... 4).contains(IntroTyping.duration(title: 6, detail: 56)))

    section("Intro — sounds")

    let cues = T.cues
    check("the sounds come in order of time", zip(cues, cues.dropFirst()).allSatisfy { $0.time <= $1.time })
    check("every sound plays within the prelude", cues.allSatisfy { $0.time >= 0 && $0.time < T.total })
    check("the surprise is heard when it notices",
          cues.contains { $0.cue == .surprise && T.phase(at: $0.time) == .noticing })
    check("the landing is heard as it lands",
          cues.contains { $0.cue == .land && abs(moves.frame(at: $0.time).point.y - target.y) < 1 })
    for cue in IntroCue.all {
        let samples = IntroScore.render(cue)
        let peak = samples.reduce(0) { max($0, abs($1)) }
        let finite = samples.allSatisfy(\.isFinite)
        check("\(cue): heard, never clipped, starts and ends in silence",
              !samples.isEmpty && finite && peak > 0.02 && peak <= 1
              && abs(samples.first ?? 1) < 0.01 && abs(samples.last ?? 1) < 0.01)
    }
    check("a sound is the same every time", IntroScore.render(.whoosh) == IntroScore.render(.whoosh))
    let music = IntroScore.music()
    check("the music is one loop of four chords",
          music.count == Int(IntroScore.loopLength * IntroScore.sampleRate))
    check("the music is never clipped", music.allSatisfy { $0.isFinite && abs($0) <= 0.56 })
    let seam = abs((music.first ?? 0) - (music.last ?? 0))
    check("the loop joins without a click", seam < 0.02)
}
