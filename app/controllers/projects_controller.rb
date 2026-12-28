# A person's projects. There's one page, /projects: each project opens in a
# popup there, and `?project=<id>` opens a given one (after saving, say).
class ProjectsController < DashboardController
  # Saving can ask GitHub about the repo; keep one person from burning
  # through the API limit.
  rate_limit to: 10, within: 1.minute, only: %i[ create update ship ],
             with: -> { redirect_to projects_path, alert: "That's a lot of saving at once. Wait a minute and try again." }

  # Only ever the signed-in person's own projects: anyone else's is a 404.
  before_action :set_project, only: %i[ update destroy ship ]
  # Shipped projects are frozen (Project#shipped?). The model refuses too.
  before_action :refuse_if_shipped, only: %i[ update destroy ship ]

  def index
    @open_project_id = params[:project].to_i if params[:project].present?
    # Just made, with Hackatime still to link: the popup asking them to.
    @hackatime_prompt = current_user.projects.find_by(id: params[:hackatime]) if params[:hackatime].present? && !current_user.hackatime_linked?
    load_page
  end

  def create
    @new_project = current_user.projects.new(new_project_params)

    if @new_project.save
      Analytics.track(current_user, "project_created")
      # Not linked yet: next comes a popup that explains Hackatime and offers
      # to link it (never a straight redirect off to another site).
      return redirect_to projects_path(hackatime: @new_project.id) unless current_user.hackatime_linked?

      redirect_to projects_path(project: @new_project.id), notice: "#{@new_project.name} is ready. Good luck!"
    else
      render_page_with_errors
    end
  end

  def update
    if save_changes
      redirect_to projects_path(project: @form_project.id), notice: "Saved."
    else
      render_page_with_errors
    end
  end

  # Saves whatever is in the form, then ships it if every requirement is met.
  # Everything is checked again here, so the page can't be trusted to.
  def ship
    return render_page_with_errors unless save_changes

    back = projects_path(project: @form_project.id)
    todo = @form_project.ship_requirements.reject(&:met).map(&:todo)
    return redirect_to back, alert: "Finish the requirements before shipping: #{todo.to_sentence}." if todo.any?

    Ship.ship!(@form_project)
    Analytics.track(current_user, "project_shipped")
    redirect_to back, notice: "Shipped! #{@form_project.name} is in review."
  rescue Ship::NotShippable => e
    redirect_to back, alert: e.message
  rescue Hackatime::Expired
    redirect_to back, alert: "Hackatime stopped accepting your link, so nothing was shipped. Link it again, then ship."
  rescue Hackatime::Error => e
    Rails.logger.warn("[hackatime] #{e.message}")
    redirect_to back, alert: "Hackatime didn't answer, so nothing was shipped. Try again in a minute."
  end

  def destroy
    @project.destroy!
    redirect_to projects_path, notice: "#{@project.name} was deleted.", status: :see_other
  end

  private

  def set_project
    @project = current_user.projects.find(params[:id])
  end

  def refuse_if_shipped
    return unless @project.shipped?

    redirect_to projects_path(project: @project.id), alert: "#{@project.name} is shipped, so it can't be changed or deleted."
  end

  # Edits a separate copy, so if it fails the card and the popup's title keep
  # showing what's actually saved.
  def save_changes
    @form_project = current_user.projects.find(@project.id)
    @form_project.update(project_params).tap do |saved|
      before, after = @form_project.saved_change_to_hackatime_projects
      Analytics.track(current_user, "hackatime_projects_picked") if saved && before.blank? && after.present?
    end
  end

  def load_page
    @projects = current_user.projects.with_attached_screenshot.includes(:ships_in_review, :standing_ships, :ships, :lock_ins).order(:created_at, :id)
    @new_project ||= current_user.projects.new
  end

  def render_page_with_errors
    load_page
    render :index, status: :unprocessable_content
  end

  # A new project starts with its name and what it is; the rest comes later.
  def new_project_params
    params.expect(project: [ :name, :description ])
  end

  def project_params
    params.expect(project: [ :name, :description, :demo_url, :repo_url, :screenshot, hackatime_projects: [] ])
  end
end
