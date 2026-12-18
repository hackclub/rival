# Sign in with Hack Club Auth (OpenID Connect, authorization code flow).
class AuthController < ApplicationController
  rate_limit to: 10, within: 1.minute, only: :callback

  def login
    # `state` ties the callback to this browser so another site can't log
    # someone in as an attacker (login CSRF).
    session[:oauth_state] = SecureRandom.hex(24)

    redirect_to HackClubAuth.authorize_url(state: session[:oauth_state]), allow_other_host: true
  end

  def callback
    expected_state = session.delete(:oauth_state)

    if params[:error].present?
      return failure("Hack Club Auth said: #{params[:error_description].presence || params[:error]}")
    end
    unless expected_state.present? && ActiveSupport::SecurityUtils.secure_compare(params[:state].to_s, expected_state)
      return failure("This sign-in link expired or wasn't started here. Please try again.")
    end
    return failure("Hack Club Auth didn't send a code back.") if params[:code].blank?

    user = User.sign_in_from_claims!(HackClubAuth.sign_in(params[:code].to_s))

    campaign = session[:campaign] # read before reset_session clears it
    reset_session # New session on sign in, against session fixation.
    session[:user_id] = user.id
    Analytics.track(user, user.previously_new_record? ? "signed_up" : "signed_in", campaign || {})
    JoinSlackChannelJob.perform_later(user.id) if user.needs_slack_channel?
    SyncSlackDisplayNameJob.perform_later(user.id) if user.slack_id.present?
    redirect_to projects_path
  rescue HackClubAuth::Error => e
    Rails.logger.warn("[auth] #{e.message}")
    failure("We couldn't sign you in. Please try again.")
  end

  def logout
    reset_session
    redirect_to root_path, status: :see_other
  end

  private

  def failure(message)
    @message = message
    render :failure, status: :bad_request
  end
end
