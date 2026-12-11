# This week's standings (everyone, by display name) and the all-time longest
# streaks. ?view=all-time shows the second.
class StandingsController < DashboardController
  def show
    ActivitySync.call(current_user)
    Standings.award_last_week_if_due!
    current_user.lock_ins.settle_due!

    @view = params[:view] == "all-time" ? "all-time" : "week"
    # On Mr. P's tour the board is made-up players (Standings::Demo), not real people.
    if current_user.onboarding_finished?
      @standings = Standings.new
      @last_week_awards = StandingsAward.where(week_start: @standings.week_start - 7).includes(:user).order(:place)
      @all_time = Standings.all_time if @view == "all-time"
    else
      @standings = Standings::Demo.standings(current_user)
      @last_week_awards = Standings::Demo.last_week_awards
      @all_time = Standings::Demo.all_time(current_user) if @view == "all-time"
    end
  end
end
