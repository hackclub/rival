# Rival in numbers (PublicStats): totals across everyone, with nobody named.
class Admin::StatsController < Admin::BaseController
  def show
    @stats = PublicStats.cached
    # Where the projected DAU's new builders come from (Growth::Simulator).
    @signups = params[:signups].presence_in(Growth::Simulator::SIGNUPS) || Growth::Simulator::SIGNUPS.first
  end
end
