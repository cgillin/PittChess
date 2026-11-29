import PittChessCore

/// Who's playing: two people sharing the phone, or one person against a bot.
enum GameSetup: Hashable {
    /// Two players take turns on the same phone.
    case passAndPlay

    /// One player against a bot.
    case bot(level: BotLevel, humanSide: Side)

    /// The side the bot plays, or nil in a pass-and-play game.
    var botSide: Side? {
        if case .bot(_, let humanSide) = self { humanSide.opponent } else { nil }
    }
}

/// How strongly a bot plays.
///
/// Levels below Stockfish's lowest rating (about 1320) are our own beginner bot; the
/// rest are Stockfish holding back. `makeOpponent(rating:engine:)` picks which.
enum BotLevel: CaseIterable, Hashable {
    case rookie
    case beginner
    case novice
    case intermediate
    case skilled
    case advanced
    case expert

    var name: String {
        switch self {
        case .rookie: "Rookie"
        case .beginner: "Beginner"
        case .novice: "Novice"
        case .intermediate: "Intermediate"
        case .skilled: "Skilled"
        case .advanced: "Advanced"
        case .expert: "Expert"
        }
    }

    /// The rating the bot plays at, shown to the player as its ELO.
    var rating: Int {
        switch self {
        case .rookie: 250
        case .beginner: 500
        case .novice: 750
        case .intermediate: 1000
        case .skilled: 1200
        case .advanced: 1450
        case .expert: 1800
        }
    }

    /// The name of this level's robot picture in the asset catalog. Each level has its
    /// own outfit, so the stronger bots look the part.
    var avatarImageName: String {
        "BotAvatar-\(name.lowercased())"
    }
}
