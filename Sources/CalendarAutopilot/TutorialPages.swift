import SwiftUI

/// Calendar Autopilot's first-run tutorial (see Tutorial.swift). Shown once on first launch,
/// before setup, and from the menu bar: Show Tutorial…
enum CalendarTutorial {
    /// `beforeSetup`: the last button reads "Set Up" because the setup window comes next.
    static func make(beforeSetup: Bool) -> Tutorial {
        Tutorial(appName: "Calendar Autopilot", pages: [
            TutorialPage(
                symbol: "calendar.badge.plus", colors: [.red, .orange],
                title: "Welcome to Calendar Autopilot",
                body: "Turn a text, an email or a screenshot into a calendar event in seconds. Nothing goes on your calendar until you say so.",
                pictureLabel: "The Calendar Autopilot icon."),
            TutorialPage(
                symbol: "text.cursor", colors: [.orange, .yellow],
                title: "Highlight and Press ⌃⌥C",
                body: "Highlight text anywhere, like a message, an email or a web page, then press Control-Option-C. Or right-click it and choose Services › Add to Calendar with Claude.",
                pictureLabel: "A message saying \"Coffee tomorrow at 10am at the Starbucks on Main St?\" highlighted, and the keys Control, Option, C.",
                picture: { AnyView(HighlightPicture()) }),
            TutorialPage(
                symbol: "camera.viewfinder", colors: [.purple, .pink],
                title: "Or Grab a Screenshot",
                body: "Press Control-Option-S and drag a box around an event on your screen. It works for flyers, invitations and photos.",
                pictureLabel: "A box being dragged around an event flyer, and the keys Control, Option, S.",
                picture: { AnyView(ScreenshotPicture()) }),
            TutorialPage(
                symbol: "rectangle.and.pencil.and.ellipsis", colors: [.blue, .teal],
                title: "Check the Card",
                body: "A small card fills in the event for you. Yellow fields are guesses, so fix anything that's off, then click Add.",
                pictureLabel: "The Add to Calendar card: Coffee, tomorrow 10:00 to 10:30, Starbucks on Main St, with the end time marked yellow as a guess, and an Add button.",
                picture: { AnyView(CardPicture()) }),
            TutorialPage(
                symbol: "sparkles", colors: [.indigo, .purple],
                title: "How It Works",
                body: "Claude reads what you captured, using your own Claude plan, and picks a calendar by your rules. After you click Add there's still an Undo.",
                pictureLabel: "Your text goes to Claude, which makes an event card for your calendar.",
                picture: { AnyView(FlowPicture()) }),
            TutorialPage(
                symbol: "checklist", colors: [.green, .teal],
                title: "Your Calendars, Your Rules",
                body: "During setup you tick the calendars to use and say in a few words what goes on each. Change them anytime from the menu bar.",
                pictureLabel: "A list of calendars, each ticked with a short note: Work for meetings and calls, Family for kids and home, Personal for everything else.",
                picture: { AnyView(CalendarsPicture()) }),
            TutorialPage(
                symbol: "menubar.rectangle", colors: [.gray, .blue],
                title: "The Menu Bar Icon",
                body: "The calendar icon in the menu bar means Calendar Autopilot is on. Its menu has Add from Clipboard, your settings and this tutorial.",
                pictureLabel: "Calendar Autopilot's menu: Add from Screenshot, Add from Clipboard, Set Up Calendars, Edit Calendar Rules, Show Tutorial.",
                picture: { AnyView(MenuPicture()) }),
            TutorialPage(
                symbol: "lock.shield", colors: [.blue, .indigo],
                title: "What It Needs",
                body: "Setup installs Claude Code and signs you in to your Claude Pro or Max plan. Your Mac also asks for Calendar access, and for Screen Recording the first time you take a screenshot.",
                pictureLabel: "Three things to allow: Claude sign-in, Calendar access, Screen Recording.",
                picture: { AnyView(NeedsPicture()) }),
        ], finishTitle: beforeSetup ? "Set Up" : "Done")
    }
}

// MARK: - Pictures

private struct Keys: View {
    var letter: String
    var body: some View {
        HStack(spacing: 8) {
            TutorialKey(label: "⌃")
            TutorialKey(label: "⌥")
            TutorialKey(label: letter, highlighted: true)
        }
    }
}

private struct Card<Content: View>: View {
    var width: CGFloat
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        content
            .frame(width: width, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(TutorialPalette.card(scheme)))
            .shadow(color: .black.opacity(0.15), radius: 16, y: 8)
    }
}

private struct HighlightPicture: View {
    var body: some View {
        VStack(spacing: 26) {
            HStack(spacing: 0) {
                Text("Hey! Want to grab ")
                Text("coffee tomorrow at 10am at the Starbucks on Main St?")
                    .background(Color.accentColor.opacity(0.3))
            }
            .font(.system(size: 13))
            .lineLimit(1)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.gray.opacity(0.22)))
            Keys(letter: "C")
        }
    }
}

private struct ScreenshotPicture: View {
    var body: some View {
        HStack(spacing: 30) {
            ZStack {
                Card(width: 170) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("BAKE SALE").font(.system(size: 18, weight: .heavy)).foregroundStyle(.pink)
                        Text("Saturday, May 3").font(.system(size: 12, weight: .semibold))
                        Text("9 am – noon").font(.system(size: 12))
                        Text("Lincoln School gym").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .padding(16)
                }
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .frame(width: 186, height: 122)
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.accentColor)
                    .offset(x: 93, y: 61)
            }
            Keys(letter: "S")
        }
    }
}

private struct CardPicture: View {
    var body: some View {
        Card(width: 290) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Add to Calendar").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Text("Coffee").font(.system(size: 18, weight: .bold))
                HStack(spacing: 6) {
                    Field(text: "Tomorrow")
                    Field(text: "10:00")
                    Field(text: "10:30", guess: true)
                }
                Field(text: "Starbucks, Main St")
                HStack {
                    Text("Personal").font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer()
                    Text("Add")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.accentColor))
                }
            }
            .padding(16)
        }
    }

    private struct Field: View {
        var text: String
        var guess = false
        var body: some View {
            Text(text)
                .font(.system(size: 12))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 8).padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(guess ? Color.yellow.opacity(0.35) : Color.primary.opacity(0.06)))
        }
    }
}

private struct FlowPicture: View {
    var body: some View {
        HStack(spacing: 14) {
            step("text.bubble", "What you captured", [.orange, .yellow])
            Image(systemName: "arrow.right").foregroundStyle(.secondary)
            step("sparkles", "Claude reads it", [.indigo, .purple])
            Image(systemName: "arrow.right").foregroundStyle(.secondary)
            step("calendar", "Card, then calendar", [.red, .orange])
        }
        .font(.system(size: 18, weight: .semibold))
    }

    private func step(_ symbol: String, _ label: String, _ colors: [Color]) -> some View {
        VStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 76, height: 76)
                .overlay(Image(systemName: symbol).font(.system(size: 32, weight: .medium)).foregroundStyle(.white))
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
        }
        .frame(width: 120)
    }
}

private struct CalendarsPicture: View {
    let rows: [(String, String, Color, Bool)] = [
        ("Work", "meetings and calls", .blue, true),
        ("Family", "kids, school, home", .green, true),
        ("Personal", "everything else", .orange, true),
        ("Holidays", "", .red, false),
    ]
    var body: some View {
        Card(width: 300) {
            VStack(alignment: .leading, spacing: 11) {
                ForEach(rows, id: \.0) { row in
                    HStack(spacing: 10) {
                        Image(systemName: row.3 ? "checkmark.square.fill" : "square")
                            .foregroundStyle(row.3 ? Color.accentColor : .secondary)
                        Circle().fill(row.2).frame(width: 9, height: 9)
                        Text(row.0).font(.system(size: 13, weight: .medium))
                        Text(row.1).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(16)
        }
    }
}

private struct MenuPicture: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Image(systemName: "calendar.badge.plus")
                .font(.system(size: 15))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.12)))
            VStack(alignment: .leading, spacing: 7) {
                Text("Highlight text, then press ⌃⌥C").foregroundStyle(.secondary)
                Text("Add from Screenshot")
                Text("Add from Clipboard")
                Divider()
                Text("Set Up Calendars…")
                Text("Edit Calendar Rules…")
                Text("Show Tutorial…").fontWeight(.semibold)
            }
            .font(.system(size: 13))
            .padding(12)
            .frame(width: 250, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(TutorialPalette.card(scheme)))
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        }
    }
}

private struct NeedsPicture: View {
    var body: some View {
        Card(width: 300) {
            VStack(alignment: .leading, spacing: 14) {
                row("person.crop.circle.badge.checkmark", "Claude sign-in", "your Pro or Max plan", .orange)
                row("calendar", "Calendar access", "Apple Calendar only", .red)
                row("rectangle.dashed.badge.record", "Screen Recording", "for screenshots", .purple)
            }
            .padding(16)
        }
    }

    private func row(_ symbol: String, _ title: String, _ note: String, _ color: Color) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color)
                .frame(width: 30, height: 30)
                .overlay(Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(note).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }
}
