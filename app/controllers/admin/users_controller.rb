class Admin::UsersController < Admin::BaseController
  before_action :set_user, only: %i[ show promote reviewer mute_shoutouts ban unban ]

  def index
    @users = paginate(User.order(:id))
  end

  def show
    @projects = @user.projects.with_attached_screenshot.order(:id)
    @pawn_transactions = @user.pawn_transactions.includes(:admin).order(created_at: :desc, id: :desc).limit(20)
  end

  def promote
    if @user.banned?
      redirect_to admin_user_path(@user), alert: "#{@user.name} is banned. Unban them first."
    elsif @user.admin?
      redirect_to admin_user_path(@user), notice: "#{@user.name} is already an admin."
    else
      @user.grant_role!(:admin)
      Rails.logger.info("[admin] user #{current_user.id} promoted user #{@user.id} to admin")
      redirect_to admin_user_path(@user), notice: "#{@user.name} is now an admin."
    end
  end

  # Reviewers review ships (never their own) and see nothing else in admin.
  # Admins already can, so they aren't made reviewers too.
  def reviewer
    reviewer = ActiveModel::Type::Boolean.new.cast(params[:reviewer])
    if @user.admin?
      return redirect_to admin_user_path(@user), alert: "#{@user.name} is an admin, so they can already review ships."
    end

    reviewer ? @user.grant_role!(:reviewer) : @user.revoke_role!(:reviewer)
    Rails.logger.info("[admin] user #{current_user.id} #{reviewer ? "made" : "removed"} user #{@user.id} #{reviewer ? "a" : "as"} reviewer")
    redirect_to admin_user_path(@user), notice: reviewer ? "#{@user.name} can review ships now." : "#{@user.name} isn't a reviewer any more."
  end

  # Muted people aren't named in #rival: their own shoutouts don't go out,
  # and the podium calls them an anonymous builder (Shoutout).
  def mute_shoutouts
    muted = ActiveModel::Type::Boolean.new.cast(params[:muted])
    @user.update!(slack_muted: muted)
    Rails.logger.info("[admin] user #{current_user.id} #{muted ? "muted" : "unmuted"} shoutouts for user #{@user.id}")
    redirect_to admin_user_path(@user), notice: muted ? "#{@user.name} won't be named in #rival." : "#{@user.name} can be named in #rival again."
  end

  # Bans someone, usually from their shop orders (User#ban!), or lets them back.
  def ban
    @user.ban!(current_user, reason: params[:reason])
    Rails.logger.info("[admin] user #{current_user.id} banned user #{@user.id}")
    redirect_to admin_user_path(@user), notice: "#{@user.name} is banned.", status: :see_other
  rescue User::NotBannable => error
    redirect_to admin_user_path(@user, anchor: "ban"), alert: error.message, status: :see_other
  end

  def unban
    @user.unban!
    Rails.logger.info("[admin] user #{current_user.id} unbanned user #{@user.id}")
    redirect_to admin_user_path(@user), notice: "#{@user.name} can use Rival again.", status: :see_other
  end

  private

  def set_user
    @user = User.find(params[:id])
  end
end
