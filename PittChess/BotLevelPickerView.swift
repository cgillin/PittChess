import SwiftUI

/// "Choose Your Opponent": pick how strong the bot is.
struct BotLevelPickerView: View {
    /// Called with the chosen level when Next is tapped.
    let next: (BotLevel) -> Void

    @State private var selected: BotLevel = .beginner

    var body: some View {
        VStack(spacing: 16) {
            // Seven tiles don't fit on one screen, so the grid scrolls and Next
            // stays put at the bottom.
            ScrollView {
                VStack(spacing: 16) {
                    BotHeader {
                        Text("Choose Your Opponent")
                            .font(.title2.bold())
                    }
                    levelTiles
                }
            }
            .scrollBounceBehavior(.basedOnSize)

            Button("Next") { next(selected) }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("bot-level-next-button")
        }
        .padding()
        .navigationTitle("Play a Bot")
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension BotLevelPickerView {
    /// Two tiles across, as many rows as it takes.
    private var levelTiles: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12
        ) {
            ForEach(BotLevel.allCases, id: \.self) { level in
                Button {
                    selected = level
                } label: {
                    LevelTile(level: level, isSelected: level == selected)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(level == selected ? .isSelected : [])
                .accessibilityIdentifier("bot-level-\(level.name.lowercased())")
            }
        }
    }
}

/// The bot's face with a title underneath. Shared by both bot screens.
struct BotHeader<Title: View>: View {
    @ViewBuilder let title: Title

    var body: some View {
        VStack(spacing: 12) {
            BotFace(size: 88)
            title
        }
        .padding(.vertical)
    }
}

/// One level: the bot's picture, its name, and its rating. The chosen one gets a
/// gold border.
private struct LevelTile: View {
    let level: BotLevel
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 8) {
            Image(level.avatarImageName)
                .resizable()
                .scaledToFit()
                .clipShape(.rect(cornerRadius: 12))
                .accessibilityHidden(true)
            Text(level.name)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            // Verbatim, so 1450 isn't shown as "1,450" like an amount.
            Text(verbatim: "\(level.rating) ELO")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(.fill.tertiary, in: .rect(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 3)
        }
        .contentShape(.rect)
    }
}

#Preview("Level picker") {
    NavigationStack {
        BotLevelPickerView { _ in }
    }
}

#Preview("Level tiles") {
    HStack(spacing: 12) {
        LevelTile(level: .rookie, isSelected: true)
        LevelTile(level: .intermediate, isSelected: false)
    }
    .padding()
}
