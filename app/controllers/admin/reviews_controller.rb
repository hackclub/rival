# Every decision reviewers have made on ships, newest first: who sent back or
# rejected what, and what they told the maker. Admin-only, so reviewers
# can't read each other's notes in bulk.
class Admin::ReviewsController < Admin::BaseController
  def index
    @action = params[:action_filter].presence_in(ShipReview::ACTIONS)
    scope = @action ? ShipReview.where(action: @action) : ShipReview.all
    @counts = ShipReview.group(:action).count
    @reviews = paginate(scope.includes(:ship, :reviewer).order(created_at: :desc, id: :desc))
  end
end
