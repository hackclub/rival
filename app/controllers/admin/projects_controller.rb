class Admin::ProjectsController < Admin::BaseController
  def index
    @projects = paginate(Project.includes(:user).order(:id))
  end

  def show
    @project = Project.includes(:user).with_attached_screenshot.find(params[:id])
  end
end
