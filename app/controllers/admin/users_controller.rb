class Admin::UsersController < Admin::BaseController
  before_action :set_user, only: %i[ show promote mute_shoutouts ]

  def index
    @users = paginate(User.order(:id))
  end

  def show
    @projects = @user.projects.with_attached_cover_image.order(:id)
    @pawn_transactions = @user.pawn_transactions.includes(:admin).order(created_at: :desc, id: :desc).limit(20)
  end

  def promote
    if @user.admin?
      redirect_to admin_user_path(@user), notice: "#{@user.name} is already an admin."
    else
      @user.grant_role!(:admin)
      Rails.logger.info("[admin] user #{current_user.id} promoted user #{@user.id} to admin")
      redirect_to admin_user_path(@user), notice: "#{@user.name} is now an admin."
    end
  end

  # Muted people aren't named in #rival: their own shoutouts don't go out,
  # and the podium calls them an anonymous builder (Shoutout).
  def mute_shoutouts
    muted = ActiveModel::Type::Boolean.new.cast(params[:muted])
    @user.update!(slack_muted: muted)
    Rails.logger.info("[admin] user #{current_user.id} #{muted ? "muted" : "unmuted"} shoutouts for user #{@user.id}")
    redirect_to admin_user_path(@user), notice: muted ? "#{@user.name} won't be named in #rival." : "#{@user.name} can be named in #rival again."
  end

  private

  def set_user
    @user = User.find(params[:id])
  end
end
