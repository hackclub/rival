# Locking in this week (LockIn), from the card under the streak on Projects.
class LockInsController < DashboardController
  def create
    lock_in = LockIn.lock!(user: current_user, project_id: params[:project_id], target_hours: params[:target_hours])
    Analytics.track(current_user, "locked_in", target_hours: lock_in.target_hours)
    redirect_to projects_path(anchor: "streak"),
      notice: "Locked in: #{lock_in.target_hours} hours on #{lock_in.project.name} and ship it by Sunday. The bonus is paid once your ship is approved."
  rescue ActiveRecord::RecordInvalid => e
    redirect_to projects_path(anchor: "streak"), alert: e.record.errors.full_messages.to_sentence
  end
end
