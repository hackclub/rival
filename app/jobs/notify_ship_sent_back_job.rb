# Tells a maker a reviewer sent their ship back for changes, or rejected it,
# with the reviewer's note (ShipDmJob). Not sent for Fraud Squad rejections,
# which they can take back.
class NotifyShipSentBackJob < ShipDmJob
  # Slack takes 3,000 characters a block, and escaping makes a note longer.
  NOTE_MAX = 2_500

  def perform(ship_id)
    ship = Ship.find_by(id: ship_id)
    return unless ship&.changes_requested? || ship&.rejected?

    name = Slack.escape(ship.name)
    note = Slack.escape(ship.review_note).truncate(NOTE_MAX).gsub(/^/, "> ")

    if ship.changes_requested?
      path = ship.project_id ? "/projects?project=#{ship.project_id}" : "/projects"
      dm(ship, "*#{name}* needs a few changes. :wrench:\n#{note}\nFix it up and ship again!", [ [ "Open your project", path ] ])
    else
      dm(ship, "*#{name}* wasn't approved.\n#{note}\nQuestions? Ask in #rival. Your next bot is waiting.", [ [ "Start a new project", "/projects" ] ])
    end
  end
end
