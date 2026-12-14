# Pays last week's top 3 once they're due (Standings::AWARD_AFTER, so late
# Hackatime data is in). Runs daily and does nothing until then, or once
# they're paid.
class AwardStandingsJob < ApplicationJob
  queue_as :default

  def perform = Standings.award_last_week_if_due!
end
