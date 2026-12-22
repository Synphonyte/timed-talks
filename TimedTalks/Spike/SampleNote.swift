import Foundation

/// M0 only: hard-coded notes, replaced by the real note model in M1.
struct SampleNote: Identifiable, Sendable {
    struct Line: Sendable {
        var text: String
        var minutes: Int?
    }

    var id: String { title }
    let title: String
    let detail: String
    let lines: [Line]

    static let all = [talk, positionTest]

    /// Meant to be read aloud, at about 130 words per minute.
    static let talk = SampleNote(
        title: "Sample talk",
        detail: "Takes about 5 minutes when read aloud at a normal pace.",
        lines: [
            Line(text: "# Why talks run late", minutes: 0),
            Line(text: ""),
            Line(text: "Good morning, and thank you for coming. I would like to talk about something every one of you has seen: a talk that runs late. The speaker looks at the clock, turns pale, and says the famous sentence: **I will go through the next slides quickly.**"),
            Line(text: ""),
            Line(text: "Nobody plans for that moment. Most speakers prepare well, know their subject, and practise at least once. And still it happens, at small meetings and at large conferences, to beginners and to people who have done this for thirty years."),
            Line(text: ""),
            Line(text: "So today I want to look at *why* it happens. Then I will show you three habits that prevent it. None of them needs talent. They only need a little honesty about time, which turns out to be the hard part."),
            Line(text: ""),
            Line(text: "## We are bad at guessing", minutes: 1),
            Line(text: ""),
            Line(text: "Let us start with the guess. Ask a speaker how long a story takes, and you will hear: about a minute. Then take a stopwatch. It is usually closer to three. We remember the story as one thought, but the audience has to hear every single word of it."),
            Line(text: ""),
            Line(text: "Practising in silence makes this worse. When you read your notes in your head, you are almost twice as fast as when you speak. You also skip the pauses, the laughter, and the moment when you look for your glass of water."),
            Line(text: ""),
            Line(text: "And then there is the audience. A good audience slows you down, because it reacts. That is a wonderful thing, but it is rarely part of the plan. A talk that fits exactly when nobody listens will be too long when people do."),
            Line(text: ""),
            Line(text: "## Habit one: say it out loud", minutes: 2),
            Line(text: ""),
            Line(text: "The first habit is simple. Practise out loud, standing up, from beginning to end. Do not stop when you make a mistake, because you cannot stop on stage either. Write down the time at every new section, not only at the end."),
            Line(text: ""),
            Line(text: "Those times in the middle are worth more than the total. If you only know that the talk took twenty minutes, you know nothing about where they went. If you know that the introduction took six of them, you know exactly what to cut."),
            Line(text: ""),
            Line(text: "Do this twice, on two different days. The second time is usually shorter, and it is much closer to what will really happen. If the two results are far apart, trust the longer one. Your audience will never complain that you finished early."),
            Line(text: ""),
            Line(text: "## Habit two: decide what can go", minutes: 3),
            Line(text: ""),
            Line(text: "The second habit is to decide in advance what you will leave out. Every talk has parts that are essential, and parts that are merely nice. On stage, under pressure, you cannot tell them apart. At your desk you can."),
            Line(text: ""),
            Line(text: "- Mark one example that you could drop."),
            Line(text: "- Mark one detail that only experts will miss."),
            Line(text: "- Never mark the ending."),
            Line(text: ""),
            Line(text: "The ending is what people take home. When a talk runs late, it is the ending that suffers, and so the most important sentence of the whole talk is spoken while people are already packing their bags. Protect it. If you have to lose two minutes, lose them in the middle, where nobody but you will ever know that something is missing."),
            Line(text: ""),
            Line(text: "## Habit three: know where you should be", minutes: 4),
            Line(text: ""),
            Line(text: "The third habit is to know, at every moment, where you should be. A clock tells you what time it is. It does not tell you whether that is good or bad. For that you need a few fixed points in your notes: by minute five I am here, by minute ten I am there."),
            Line(text: ""),
            Line(text: "With such points, being late is no longer a surprise at the end. It is a small correction in the middle. You notice it after thirty seconds, you leave out one example, and you are back on time. Nobody sees it, and you stay calm."),
            Line(text: ""),
            Line(text: "So: say it out loud, decide what can go, and know where you should be. That is all. Thank you very much, and please notice that we have finished **exactly on time**.", minutes: 5),
        ])

    /// Every kind of row in many sizes, ending with a blank line.
    static let positionTest = SampleNote(
        title: "Position test",
        detail: "A long note with mixed fonts, to compare computed and real row positions.",
        lines: positionTestLines)

    private static var positionTestLines: [Line] {
        let long = "This paragraph is long enough to wrap into several rows on every device, "
            + "with **bold**, *italic* and `monospaced` words in between, so that rows of one line differ. "
        var lines: [Line] = []
        for section in 1...40 {
            lines += [
                Line(text: "# Section \(section)", minutes: section),
                Line(text: String(repeating: long, count: 1 + section % 4)),
                Line(text: ""),
                Line(text: "## Lists and symbols"),
                Line(text: "- A short item"),
                Line(text: "- An item with tall symbols: 👩‍🚀 🎤 ⏱️ and other scripts: 日本語, العربية, हिन्दी, ภาษาไทย"),
                Line(text: "```"),
                Line(text: "let elapsed = clock.now - start  // line \(section)"),
                Line(text: "```"),
                Line(text: "### A heading that is long enough to wrap on a phone in portrait orientation"),
                Line(text: "Short line."),
            ]
        }
        return lines + [Line(text: "The end, followed by one blank line."), Line(text: "")]
    }
}
