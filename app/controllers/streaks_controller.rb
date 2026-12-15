# The streak strip on Projects, loaded in a lazy Turbo frame because it asks
# Hackatime for fresh days first (ActivitySync), and its details popup.
class StreaksController < DashboardController
  # `refresh` skips the cache and asks Hackatime for their projects again.
  rate_limit to: 30, within: 1.minute, if: -> { params[:refresh].present? }

  def show
    @streak = ActivitySync.call(current_user)
    if !current_user.hackatime_linked? || current_user.rival_hackatime_projects.empty?
      @setup_projects = current_user.projects.order(:created_at, :id).pluck(:id, :name)
      @tracked = trackable_projects if @setup_projects.any? && current_user.hackatime_linked?
    end
    @goal = Goal.for(current_user)
    current_user.lock_ins.settle_due!
    @lock_in = LockIn.current_for(current_user)
    @lock_in_projects = current_user.projects.where.not(hackatime_projects: []).order(:created_at, :id) unless @lock_in
    render layout: false
  end

  private

  # Hackatime projects they could count for a bot, the likeliest first: one
  # named like a bot of theirs, then the most time. Nil when Hackatime can't
  # say (if it stopped accepting the link, they're now unlinked).
  def trackable_projects
    tracked = Hackatime.projects(current_user, refresh: params[:refresh].present?).select { it.seconds >= 60 }
    shipped = Ship.claimed_hackatime_projects(current_user, among: tracked.map(&:name))
    bots = @setup_projects.map { |_, name| name.parameterize }
    tracked.reject { shipped.include?(it.name) }
           .sort_by { [ bots.include?(it.name.parameterize) ? 0 : 1, -it.seconds ] }
  rescue Hackatime::Error => e
    Rails.logger.warn("[hackatime] #{e.message}")
    nil
  end
end
