# Mr. P DMs a maker that their ship was approved, and what it paid. Not someone
# who's muted him (User#slack_muted) or has no Slack. It's only news: if Slack
# won't take it, it's dropped, and only a rate limit is tried again, since
# anything else might have arrived and would be sent twice.
class NotifyShipApprovedJob < ApplicationJob
  queue_as :default

  retry_on Slack::RateLimited, wait: 30.seconds, attempts: 5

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

    user = ship.user
    return unless Slack.configured? && user.slack_id.present? && !user.slack_muted? && !user.banned?

    text, blocks = message(ship, lock_in_pawns)
    Slack.post(channel: user.slack_id, text:, blocks:)
  rescue Slack::RateLimited
    raise
  rescue Slack::Error => e
    Rails.logger.warn("[slack] telling user #{ship.user_id} about ship #{ship.id} failed: #{e.message}")
  end

  private

  # The plain text (for notifications) and the Block Kit blocks with buttons.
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
    buttons = [ { text: "Start a new project", url: "#{Program::URL}/projects" } ]
    buttons << { text: "Spend your pawns", url: "#{Program::URL}/shop" } if ship.pawns.positive? || lock_in_pawns.positive?

    blocks = [
      { type: "section", text: { type: "mrkdwn", text: body } },
      { type: "actions", elements: buttons.map { |b| { type: "button", text: { type: "plain_text", text: b[:text] }, url: b[:url] } } }
    ]
    [ body.gsub(/[*]/, ""), blocks ]
  end
end
