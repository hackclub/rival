# Ships to review. Open to reviewers as well as admins (see
# User#can_review?); everything else in admin stays admin-only. Pending by
# default, oldest first: first shipped, first reviewed.
class Admin::ShipsController < Admin::BaseController
  skip_before_action :require_admin
  before_action :require_reviewer
  before_action :set_ship, only: %i[ show request_changes reject ]

  def index
    @status = params[:status].presence_in(Ship::STATUSES + %w[ all ]) || "pending"
    @counts = Ship.group(:status).count
    scope = @status == "all" ? Ship.all : Ship.where(status: @status)
    scope = @status == "pending" ? scope.order(:created_at, :id) : scope.order(created_at: :desc, id: :desc)
    @ships = paginate(scope.includes(:user))
  end

  def show
    @reviews = @ship.reviews.includes(:reviewer)
    @other_ships = @ship.user.ships.where.not(id: @ship.id).order(created_at: :desc, id: :desc)
  end

  def request_changes
    decide { @ship.request_changes!(current_user, note: params[:note]) }
  end

  def reject
    decide { @ship.reject!(current_user, note: params[:note]) }
  end

  private

  def set_ship
    @ship = Ship.includes(:user).find(params[:id])
  end

  def decide
    yield
    Rails.logger.info("[admin] user #{current_user.id} marked ship #{@ship.id} #{@ship.status}")
    redirect_to admin_ships_path, notice: "#{@ship.name}: #{@ship.status.humanize(capitalize: false)}.", status: :see_other
  rescue Ship::NotReviewable => error
    redirect_to admin_ship_path(@ship), alert: error.message, status: :see_other
  end
end
