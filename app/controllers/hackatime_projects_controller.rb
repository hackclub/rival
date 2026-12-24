# The Hackatime projects someone can pick for a project, for the picker in its
# popup. Loaded lazily (a Turbo frame) so the page never waits on Hackatime.
class HackatimeProjectsController < DashboardController
  # `refresh` skips the cache and asks Hackatime again.
  rate_limit to: 30, within: 1.minute

  def index
    @project = params[:project].present? ? current_user.projects.find(params[:project]) : current_user.projects.new
    # What's ticked in the form right now, if it was re-shown with errors.
    @selected = params.key?(:selected) ? Array(params[:selected]).map(&:to_s).compact_blank : @project.hackatime_projects
    @taken = taken_by_other_projects

    @tracked = tracked_projects
    render layout: false
  end

  private

  # Nil when Hackatime isn't linked (or just stopped accepting the link), and
  # :unavailable when it didn't answer.
  def tracked_projects
    return unless current_user.hackatime_linked?

    Hackatime.projects(current_user, refresh: params[:refresh].present?)
  rescue Hackatime::Expired
    nil
  rescue Hackatime::Error => e
    Rails.logger.warn("[hackatime] #{e.message}")
    :unavailable
  end

  # { Hackatime project name => why it can't be picked here }: it counts for
  # another project, or was shipped with one (even one since deleted).
  def taken_by_other_projects
    taken = {}
    current_user.projects.where.not(id: @project.id).where("cardinality(hackatime_projects) > 0")
                .pluck(:name, :hackatime_projects)
                .each { |name, picked| picked.each { taken[it] = "on #{name}" } }
    shipped = current_user.ships.standing
    shipped.where.not(project_id: @project.id).or(shipped.where(project_id: nil))
                .pluck(:name, :hackatime_projects)
                .each { |name, picked| picked.each { taken[it] = "shipped with #{name}" } }
    taken
  end
end
