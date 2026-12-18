import SwiftUI
import OpenIslandCore

enum IslandDesignPalette {
    enum Neutral {
        /// What is live: a working agent's dot, the charging bolt and ring, the timer, done ticks.
        /// The same white the glow rests on, written once (`IslandHaloRGB.neutral`).
        static let live = IslandHaloRGB.neutral.color
        /// What is at rest: agent tiles, tool chips, the running count, the rain chance, the subagents title.
        static let rest = Color(red: 161.0 / 255.0, green: 161.0 / 255.0, blue: 166.0 / 255.0)
        /// A finished agent.
        static let done = Color(red: 142.0 / 255.0, green: 142.0 / 255.0, blue: 147.0 / 255.0)
    }

    enum Status {
        static let waitingAggregate = Color(red: 231.0 / 255.0, green: 167.0 / 255.0, blue: 98.0 / 255.0)
        static let waitingForApproval = Color(red: 244.0 / 255.0, green: 164.0 / 255.0, blue: 164.0 / 255.0)
        static let waitingForAnswer = waitingForApproval
        static let running = Neutral.live
        static let completed = Neutral.done
        static let inactive = V6Palette.paper.opacity(0.38)
        static let idle = V6Palette.paper.opacity(0.35)

        static func tint(for phase: SessionPhase) -> Color {
            switch phase {
            case .waitingForApproval:
                waitingForApproval
            case .waitingForAnswer:
                waitingForAnswer
            case .running:
                running
            case .completed:
                completed
            }
        }

        static func tint(for phase: SessionPhase, presence: IslandSessionPresence) -> Color {
            if phase == .waitingForApproval || phase == .waitingForAnswer {
                return tint(for: phase)
            }

            switch presence {
            case .running:
                return running
            case .active:
                return completed
            case .inactive:
                return inactive
            }
        }
    }
}
