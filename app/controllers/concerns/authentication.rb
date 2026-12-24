# Who is signed in, and a guard for pages that need someone to be.
module Authentication
  extend ActiveSupport::Concern

  included do
    helper_method :current_user, :signed_in?
  end

  private

  def current_user
    return @current_user if defined?(@current_user)
    @current_user = session[:user_id] && User.find_by(id: session[:user_id])
  end

  def signed_in? = current_user.present?

  def require_sign_in
    redirect_to login_path unless signed_in?
  end

  # Admin pages are hidden from everyone else, not just forbidden.
  def require_admin
    raise ActionController::RoutingError, "Not Found" unless current_user&.admin?
  end

  # Ship review is open to reviewers as well as admins; nothing else is.
  def require_reviewer
    raise ActionController::RoutingError, "Not Found" unless current_user&.can_review?
  end
end
