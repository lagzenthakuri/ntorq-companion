import NtorqProtocol

/// SF Symbol and short label for each dashboard arrow (one table for every screen).
enum ArrowSymbol {
    static let pickable: [(Arrow, String)] = [
        (.left, "Left"), (.slightLeft, "Slight L"), (.straight, "Straight"), (.slightRight, "Slight R"),
        (.right, "Right"), (.uTurn, "U-turn"), (.destination, "Arrive"),
    ]

    static func name(_ arrow: Arrow) -> String {
        switch arrow {
        case .left, .sharpLeft: return "arrow.turn.up.left"
        case .slightLeft: return "arrow.up.left"
        case .right, .sharpRight: return "arrow.turn.up.right"
        case .slightRight: return "arrow.up.right"
        case .uTurn: return "arrow.uturn.down"
        case .straight: return "arrow.up"
        case .destination: return "flag.checkered"
        }
    }
}
