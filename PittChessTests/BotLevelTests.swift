import PittChessCore
import Testing
import UIKit

@testable import PittChess

// The levels on the "Choose Your Opponent" screen.

@MainActor @Test func levelsAreListedWeakestFirst() {
    let ratings = BotLevel.allCases.map(\.rating)
    #expect(ratings == ratings.sorted())
    #expect(Set(ratings).count == ratings.count)
}

@MainActor @Test func beginnerLevelsShowTheRatingTheBotReallyPlaysAt() {
    // Below Stockfish's lowest rating, the beginner bot uses its closest level. The
    // ELO on the card must be exactly one of those levels, not a rounded-off one.
    let beginnerRatings = Set(BeginnerStyle.levels.map(\.rating))
    for level in BotLevel.allCases where level.rating < EngineStrength.lowestRating {
        #expect(beginnerRatings.contains(level.rating), "\(level.name) has no beginner style")
    }
}

@MainActor @Test func everyLevelHasItsOwnAvatarInTheAssetCatalog() {
    let names = BotLevel.allCases.map(\.avatarImageName)
    #expect(Set(names).count == names.count)
    for level in BotLevel.allCases {
        #expect(UIImage(named: level.avatarImageName) != nil, "No picture for \(level.name)")
    }
}
