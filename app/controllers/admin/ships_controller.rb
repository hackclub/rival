# Ships to review. Open to reviewers as well as admins (see
# User#can_review?); everything else in admin stays admin-only. Pending by
# default, oldest first: first shipped, first reviewed.
class Admin::ShipsController < Admin::BaseController
  skip_before_action :require_admin
  before_action :require_reviewer
  before_action :set_ship, only: %i[ show trust send_to_fraud approve request_changes reject dismiss_flag ]

  def index
    @status = params[:status].presence_in(Ship::STATUSES + %w[ all ]) || "pending"
    @counts = Ship.group(:status).count
    scope = @status == "all" ? Ship.all : Ship.where(status: @status)
    scope = Ship::IN_REVIEW.include?(@status) ? scope.order(:created_at, :id) : scope.order(created_at: :desc, id: :desc)
    @ships = paginate(scope.includes(:user, :flags))
  end

  def show
    @reviews = @ship.reviews.includes(:reviewer)
    # What Hackatime and the Fraud Squad think of someone is for whoever
    # reviews them, not for them.
    @show_trust = @ship.user_id != current_user.id
    @reviews = @reviews.where.not(action: ShipReview::STAFF_ONLY) unless @show_trust
    @other_ships = @ship.user.ships.where.not(id: @ship.id).order(created_at: :desc, id: :desc)
  end

  # How far Hackatime trusts the maker, and the ship's flags (a lazy Turbo
  # frame, so the page never waits on Hackatime). Asked again if the ship's
  # undecided and it's been a while; if Hackatime won't say, the last answer
  # stands, marked as old.
  def trust
    raise ActionController::RoutingError, "Not Found" if @ship.user_id == current_user.id

    if (error = @ship.refresh_trust)
      @trust_error = error.is_a?(Hackatime::Expired) ? "Their Hackatime link isn't working, so they need to link it again." : "Hackatime didn't answer just now."
    end
    @ship.sync_flags!
    @flags = @ship.flags.by_severity.includes(:dismissed_by)
    render layout: false
  end

  def dismiss_flag
    @ship.dismiss_flag!(@ship.flags.find(params[:flag_id]), current_user, reason: params[:reason])
    Rails.logger.info("[admin] user #{current_user.id} dismissed flag #{params[:flag_id].to_i} on ship #{@ship.id}")
    redirect_to admin_ship_path(@ship), notice: "Flag dismissed for #{@ship.name}.", status: :see_other
  rescue Ship::NotReviewable => error
    redirect_to admin_ship_path(@ship), alert: error.message, status: :see_other
  end

  def send_to_fraud
    decide { @ship.send_to_fraud_review!(current_user) }
  end

  # Pays the maker, so it takes the most checks (Ship#approve!).
  def approve
    decide { @ship.approve!(current_user, hours: params[:hours], note: params[:note], time_note: params[:time_note]) }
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
    redirect_to admin_ships_path, notice: "#{@ship.name}: #{@ship.status_label.downcase_first}.", status: :see_other
  rescue Ship::NotReviewable => error
    redirect_to admin_ship_path(@ship), alert: error.message, status: :see_other
  end
end
