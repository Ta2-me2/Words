import Foundation

/// Wordy: which state it is in, how it moves from one to the next, and what
/// the AI layer makes it do — all without a window.

func checkWordyStates() {
    section("Wordy: the table of changes")

    let all = WordyState.allCases
    check("nine states", all.count == 9)
    check("none leads to itself", all.allSatisfy { !$0.allowedNext.contains($0) })
    check("only rest leads into sleep",
          all.filter { $0.allowedNext.contains(.sleeping) } == [.rest])
    check("thinking and talking allow no reaction and no sleep",
          [WordyState.thinking, .talking].allSatisfy { state in
              state.allowedNext.isDisjoint(with: [.happy, .sympathy, .greeting, .sleeping])
          })
    check("rest leads to all the others", WordyState.rest.allowedNext == Set(all).subtracting([.rest]))
    check("exactly three are reactions",
          Set(all.filter(\.isOneShot)) == [.happy, .sympathy, .greeting])
    check("and exactly those have a length",
          Set(all.filter { $0.duration != nil }) == Set(all.filter(\.isOneShot)))
    check("no model looks like an error", WordyState.noModel.pose == WordyState.error.pose)
}

func checkWordyMind() {
    section("Wordy: a reaction goes back to rest")

    for reaction in [WordyState.happy, .sympathy, .greeting] {
        var mind = WordyMind()
        let length = reaction.duration!
        check("\(reaction) starts", mind.react(reaction, at: 10))
        check("\(reaction) plays", mind.state(at: 10.1) == reaction && mind.state(at: 10 + length - 0.01) == reaction)
        check("\(reaction) ends in rest", mind.state(at: 10 + length) == .rest)
        check("\(reaction) says when it ends",
              mind.nextChange(after: 10.1) == 10 + length && mind.nextChange(after: 10 + length) == nil)
        check("\(reaction) is not started again while it plays", !mind.react(reaction, at: 11))
    }

    section("Wordy: a reaction goes back to the base state")

    for (layer, base) in [(WordyLayer.failed, WordyState.error), (.noModel, .noModel)] {
        var mind = WordyMind()
        mind.setLayer(layer)
        check("\(layer): starts from \(base)", mind.state(at: 0) == base)
        mind.react(.happy, at: 0)
        check("\(layer): reacts", mind.state(at: 1) == .happy)
        check("\(layer): returns to \(base)", mind.state(at: 2.6) == base)
    }

    section("Wordy: while the AI works")

    var busy = WordyMind()
    busy.setLayer(.thinking)
    check("no reaction is taken while it thinks", !busy.react(.happy, at: 0) && busy.state(at: 0) == .thinking)
    busy.setLayer(.talking)
    check("nor while it talks", !busy.react(.greeting, at: 0) && busy.state(at: 0) == .talking)

    var cut = WordyMind()
    cut.react(.happy, at: 0)
    cut.setLayer(.talking)
    cut.setLayer(.idle)
    check("a reaction that was running is dropped", cut.state(at: 0.5) == .rest)

    section("Wordy: sleep")

    var sleeper = WordyMind()
    check("falls asleep from rest", sleeper.sleep(at: 0) && sleeper.state(at: 0) == .sleeping)
    check("a reaction wakes it", sleeper.react(.greeting, at: 1) && sleeper.state(at: 1.5) == .greeting)
    check("and it is awake after", sleeper.state(at: 1 + 3.2) == .rest)
    sleeper.sleep(at: 10)
    sleeper.setLayer(.thinking)
    check("thinking wakes it", sleeper.state(at: 10) == .thinking)
    sleeper.setLayer(.idle)
    check("and it stays awake", sleeper.state(at: 11) == .rest)
    sleeper.wake()
    check("wake is harmless awake", sleeper.state(at: 12) == .rest)
    var failing = WordyMind()
    failing.setLayer(.failed)
    check("does not sleep through an error", !failing.sleep(at: 0) && failing.state(at: 0) == .error)

    section("Wordy: any order of events keeps to the table")

    var mind = WordyMind()
    var clock = 0.0
    var seed: UInt64 = 42
    func next() -> UInt64 {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return seed >> 33
    }
    let layers: [WordyLayer] = [.idle, .thinking, .talking, .failed, .noModel]
    let reactions: [WordyState] = [.happy, .sympathy, .greeting]
    var seen: Set<WordyState> = [mind.state(at: clock)]
    var previous = mind.state(at: clock)
    var violation: String?
    for _ in 0 ..< 5000 {
        switch next() % 5 {
        case 0: mind.setLayer(layers[Int(next() % 5)])
        case 1: mind.react(reactions[Int(next() % 3)], at: clock)
        case 2: mind.sleep(at: clock)
        case 3: mind.wake()
        default: clock += 0.1 + Double(next() % 39) / 10
        }
        let now = mind.state(at: clock)
        if now != previous, !previous.allowedNext.contains(now), violation == nil {
            violation = "\(previous) → \(now) at \(clock)"
        }
        seen.insert(now)
        previous = now
    }
    check("5000 events, no change outside the table\(violation.map { ": " + $0 } ?? "")", violation == nil)
    check("and every state came up", seen.count == WordyState.allCases.count)
}

func checkWordyLayer() {
    section("Wordy: the AI layer's word")

    let unready: [AIReadiness] = [.turnedOff, .preparing, .unsupported, .notInstalled("X"), .retired("X"), .needsSetup("API")]
    for readiness in unready {
        check("\(readiness): no model, whatever else is going on",
              WordyLayer(readiness: readiness, isResponding: true, answerSoFar: "Das", failure: .timeout) == .noModel)
    }
    check("waiting for the first words: thinking",
          WordyLayer(readiness: .ready, isResponding: true, answerSoFar: "", failure: nil) == .thinking)
    check("words arriving: talking",
          WordyLayer(readiness: .ready, isResponding: true, answerSoFar: "Das", failure: nil) == .talking)
    check("a failure: failed",
          WordyLayer(readiness: .ready, isResponding: false, answerSoFar: "", failure: .noNetwork) == .failed)
    check("nothing: idle",
          WordyLayer(readiness: .ready, isResponding: false, answerSoFar: "Das", failure: nil) == .idle)
}

func checkWordyBesideTheChat() {
    section("Wordy: beside the card and in the chat")

    check("before any conversation a ready engine is idle", WordyLayer(readiness: .ready) == .idle)
    for readiness in [AIReadiness.turnedOff, .preparing, .unsupported, .notInstalled("X"), .retired("X"), .needsSetup("API")] {
        check("before any conversation, \(readiness) is no model", WordyLayer(readiness: readiness) == .noModel)
    }
    check("an answer under way is thinking", WordyState.forAnswerRow(text: "", isProblem: false) == .thinking)
    check("an answer is at rest", WordyState.forAnswerRow(text: "Das Haus", isProblem: false) == .rest)
    check("a problem is an error, empty or not",
          WordyState.forAnswerRow(text: "No network.", isProblem: true) == .error
          && WordyState.forAnswerRow(text: "", isProblem: true) == .error)
}

func checkWordyFromAssistant() async {
    section("Wordy: the card assistant's layer")

    let learner = LearnerBrief(learning: "German", meanings: "English", words: 2, knownWell: 0, streakDays: 1, isPractice: false)
    let card = CardBrief(
        word: "das Haus", gender: nil, meaning: "house", example: "", exampleTranslation: "", note: "",
        deck: nil, stage: .review, lapses: 0, isStruggling: false, shows: .word, isRevealed: false, hasPicture: false
    )
    func assistant(on engine: any AIEngine) -> CardAssistant {
        CardAssistant(entryID: UUID(), learner: learner, card: card, picture: nil, library: [], engine: engine)
    }
    func ask(_ assistant: CardAssistant) async {
        assistant.ask("What does it mean?")
        await waitUntil { !assistant.isResponding }
    }

    let streaming = FakeAIEngine()
    var current: CardAssistant?
    var layers: [WordyLayer] = []
    streaming.scripts = [FakeScript(chunks: ["Das", "Das Haus"], beforeChunk: { index in
        if index == 0 {
            layers.append(current?.wordyLayer ?? .idle)
        } else {
            await waitUntil { current?.messages.last?.text == "Das" }
            layers.append(current?.wordyLayer ?? .idle)
        }
    })]
    let talker = assistant(on: streaming)
    current = talker
    check("before a question: idle", talker.wordyLayer == .idle)
    await ask(talker)
    check("thinking, then talking", layers == [.thinking, .talking])
    check("and idle after the answer", talker.wordyLayer == .idle)

    for failure in AIFailure.examples where failure != .contextFull {
        let broken = FakeAIEngine()
        broken.scripts = [FakeScript(chunks: [], failure: failure)]
        let victim = assistant(on: broken)
        await ask(victim)
        var mind = WordyMind()
        mind.setLayer(victim.wordyLayer)
        check("\(failure): Wordy shows an error", victim.wordyLayer == .failed && mind.state(at: 0) == .error)
        victim.startOver()
        check("\(failure): Start Over clears it", victim.wordyLayer == .idle)
    }

    for readiness in [AIReadiness.notInstalled("Gemma 3 4B"), .needsSetup("API")] {
        let missing = FakeAIEngine()
        missing.readiness = readiness
        let waiting = assistant(on: missing)
        var mind = WordyMind()
        mind.setLayer(waiting.wordyLayer)
        check("\(readiness): no model", waiting.wordyLayer == .noModel && mind.state(at: 0) == .noModel)
    }
}

func checkWordyStill() {
    section("Wordy: Reduce Motion")

    for state in WordyState.allCases {
        let m = Motion.at(clock: 123.4, since: 1.1, state: state, pose: state.pose, still: true)
        check("\(state): no motion of its own", m == Motion())
    }
    var worst: String?
    for a in WordyState.allCases {
        for b in WordyState.allCases where a != b {
            var transition = WordyTransition(state: a, at: 10)
            transition.change(to: b, at: 20)
            for clock in [20.0, 20.1, 20.3, 21, 23.7, 1234.5] {
                let frame = transition.frame(at: clock, still: true)
                if frame.motion != Motion() || frame.pose != b.pose, worst == nil { worst = "\(a) → \(b) at \(clock)" }
            }
        }
    }
    check("every change shows the new pose at once, motionless\(worst.map { ": " + $0 } ?? "")", worst == nil)
}

/// Plays every change of state at 60 fps and compares the biggest jump from one
/// frame to the next with the biggest jump either state makes on its own. A
/// change should move no faster than the states themselves do.
func checkWordyTransitions() {
    section("Wordy: changes of state without a jerk")

    let fps = 60.0
    let settling = WordyTransition.settling

    struct Jumps { var rise = 0.0, squash = 0.0, tilt = 0.0 }

    func jumps(_ frames: [(Pose, Motion)]) -> Jumps {
        var j = Jumps()
        for (a, b) in zip(frames, frames.dropFirst()) {
            j.rise = max(j.rise, abs(b.1.rise - a.1.rise))
            j.squash = max(j.squash, abs((b.0.squash + b.1.squash) - (a.0.squash + a.1.squash)))
            j.tilt = max(j.tilt, abs((b.0.tilt + b.1.tilt) - (a.0.tilt + a.1.tilt)))
        }
        return j
    }

    var alone: [WordyState: Jumps] = [:]
    for state in WordyState.allCases {
        let frames = (0 ..< Int(8 * fps)).map { i -> (Pose, Motion) in
            let s = Double(i) / fps
            return (state.pose, Motion.at(clock: 50 + s, since: s, state: state, pose: state.pose, still: false))
        }
        alone[state] = jumps(frames)
    }

    func run(eased: Bool) -> (failures: Int, total: Int) {
        var failures = 0
        var total = 0
        for a in WordyState.allCases {
            for b in WordyState.allCases where a != b {
                for change in [37.0, 41.3, 44.85] {
                    total += 1
                    var transition = WordyTransition(state: a, at: change - 5)
                    transition.change(to: b, at: change)
                    let frames = (0 ..< Int(1.2 * fps)).map { i -> (Pose, Motion) in
                        let clock = change + Double(i) / fps
                        let since = clock - change
                        if eased {
                            // The first version: the breathing rhythm itself eased between states.
                            let t = Motion.ease(min(since / settling, 1))
                            let pose = Pose.between(a.pose, b.pose, t)
                            return (pose, Motion.at(clock: 7e8 + clock, since: since, state: b, pose: pose, still: false))
                        }
                        let frame = transition.frame(at: clock, still: false)
                        return (frame.pose, frame.motion)
                    }
                    let j = jumps(frames)
                    // The pose may travel as fast as the easing moves it
                    // (smoothstep peaks at 1.5× the average).
                    let ease = 1.5 / (settling * fps)
                    let limit = Jumps(
                        rise: max(alone[a]!.rise, alone[b]!.rise) * 1.25 + 0.002,
                        squash: max(alone[a]!.squash, alone[b]!.squash) * 1.25 + 0.004
                            + abs(b.pose.squash - a.pose.squash) * ease,
                        tilt: max(alone[a]!.tilt, alone[b]!.tilt) * 1.25 + 0.3
                            + abs(b.pose.tilt - a.pose.tilt) * ease
                    )
                    if max(j.rise / limit.rise, j.squash / limit.squash, j.tilt / limit.tilt) > 1 { failures += 1 }
                }
            }
        }
        return (failures, total)
    }

    let now = run(eased: false)
    let before = run(eased: true)
    check("\(now.total - now.failures)/\(now.total) changes of state are smooth", now.failures == 0 && now.total == 216)
    check("the check catches the first version's jerk (\(before.failures)/\(before.total))", before.failures > 0)

    section("Wordy: a change in the middle of a change")

    func same(_ a: Pose, _ b: Pose) -> Bool {
        let x = [a.eyeOpen, a.lid, a.lidSlant, a.happiness, a.closed, a.gaze.x, a.gaze.y, a.tilt, a.squash, a.bob, a.breath, a.scale]
        let y = [b.eyeOpen, b.lid, b.lidSlant, b.happiness, b.closed, b.gaze.x, b.gaze.y, b.tilt, b.squash, b.bob, b.breath, b.scale]
        return zip(x, y).allSatisfy { abs($0 - $1) < 1e-9 }
    }
    for (a, b, c) in [(WordyState.rest, WordyState.happy, WordyState.thinking),
                      (.talking, .error, .rest),
                      (.sleeping, .greeting, .sympathy)] {
        var transition = WordyTransition(state: a, at: 0)
        transition.change(to: b, at: 5)
        let before = transition.frame(at: 5.3, still: false).pose
        transition.change(to: c, at: 5.3)
        let after = transition.frame(at: 5.3, still: false).pose
        check("\(a) → \(b) → \(c): the pose does not jump", same(before, after))
    }
}

func checkWordyDriver() {
    section("Wordy: the driver")

    var now = 0.0
    let driver = WordyDriver(clock: { now })
    check("starts at rest", driver.state == .rest)
    driver.update(layer: .failed)
    check("a failure: error", driver.state == .error)
    driver.react(.happy)
    check("a reaction over it", driver.state == .happy)
    now = 3
    driver.refresh()
    check("and back to the error", driver.state == .error)
    driver.update(layer: .idle)
    check("a good layer: rest", driver.state == .rest)
    driver.sleep()
    check("sleeps", driver.state == .sleeping)
    driver.wake()
    check("wakes", driver.state == .rest)
}
