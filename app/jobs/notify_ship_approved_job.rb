# Mr. P DMs a maker that their ship was approved, and what it paid (ShipDmJob).
class NotifyShipApprovedJob < ShipDmJob
  # Each one is picked at random, so the DMs don't all read the same.
  OPENERS = [
    "*%{name}* is approved! :tada:",
    "Ding! *%{name}* passed review. :chess_pawn:",
    "*%{name}* is approved. Nice work!",
    "*%{name}* got the stamp. :white_check_mark:"
  ].freeze
  # Rewards and what they can do next.
  NEXT_STEPS = [
    "Got another bot brewing?",
    "What's next?",
    "Ship twice. Start the next one."
  ].freeze

  def perform(ship_id, lock_in_pawns = 0)
    ship = Ship.find_by(id: ship_id)
    return unless ship&.approved?

    dm(ship, *message(ship, lock_in_pawns))
  end

  private

  # The words, and the buttons under them.
  def message(ship, lock_in_pawns)
    opener = OPENERS.sample % { name: Slack.escape(ship.name) }

    rewards = []
    rewards << if ship.pawns.positive?
      streak = " (#{ship.streak_bonus_pawns} from streak)" if ship.streak_bonus_pawns.positive?
      "That's *#{ship.pawns} #{"pawn".pluralize(ship.pawns)}*#{streak}."
    else
      "Those minutes are banked for your next ship."
    end
    rewards << "Lock-in bonus: *#{lock_in_pawns} more*." if lock_in_pawns.positive?

    body = [ opener, *rewards, NEXT_STEPS.sample ].join("\n")
    buttons = [ [ "Start a new project", "/projects" ] ]
    buttons << [ "Spend your pawns", "/shop" ] if ship.pawns.positive? || lock_in_pawns.positive?
    [ body, buttons ]
  end
end
