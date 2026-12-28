# The streak strip on Projects, loaded in a lazy Turbo frame because it asks
# Hackatime for fresh days first (ActivitySync), and its details popup.
class StreaksController < DashboardController
  def show
    @streak = ActivitySync.call(current_user)
    if !current_user.hackatime_linked? || current_user.rival_hackatime_projects.empty?
      @setup_projects = current_user.projects.order(:created_at, :id).pluck(:id, :name)
    end
    @goal = Goal.for(current_user)
    current_user.lock_ins.settle_due!
    @lock_in = LockIn.current_for(current_user)
    @lock_ins_in_review = LockIn.awaiting_review_for(current_user)
    # Ones already shipped can't be locked in on (LockIn).
    @lock_in_projects = current_user.projects.where.not(hackatime_projects: []).where.missing(:standing_ships).order(:created_at, :id) unless @lock_in
    render layout: false
  end
end
