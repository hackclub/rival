# Links the signed-in person's Hackatime account (OAuth authorization code
# flow with PKCE). Not a way to sign in: it only adds Hackatime to a user.
class HackatimeLinksController < DashboardController
  rate_limit to: 10, within: 1.minute, only: :callback

  # Off to Hackatime. `?project=<id>` is where to come back to afterwards.
  def new
    verifier, challenge = Hackatime.pkce_pair
    # `state` ties the callback to this browser, so nobody else can link
    # their Hackatime to this account.
    session[:hackatime_link] = { "state" => SecureRandom.hex(24), "verifier" => verifier,
                                 "project_id" => params[:project].to_i.nonzero? }

    redirect_to Hackatime.authorize_url(state: session[:hackatime_link]["state"], code_challenge: challenge),
                allow_other_host: true
  end

  def callback
    link = session.delete(:hackatime_link) || {}
    @return_to = return_path(link["project_id"])

    return failure("Hackatime wasn't linked (#{params[:error_description].presence || params[:error]}). Link it from your project whenever you're ready.") if params[:error].present?
    unless link["state"].present? && ActiveSupport::SecurityUtils.secure_compare(params[:state].to_s, link["state"])
      return failure("That Hackatime link expired or wasn't started here. Try again.")
    end
    return failure("Hackatime didn't send a code back. Try again.") if params[:code].blank?

    token, identity = Hackatime.link(params[:code].to_s, code_verifier: link["verifier"])

    if current_user.update(hackatime_uid: identity.uid, hackatime_access_token: token,
                           hackatime_trust_level: identity.trust_level,
                           hackatime_trust_checked_at: Time.current, hackatime_linked_at: Time.current)
      Hackatime.forget(current_user)
      Analytics.track(current_user, "hackatime_linked")
      redirect_to @return_to, notice: "Hackatime is linked. Your hours will count."
    else
      failure("That Hackatime account #{current_user.errors[:hackatime_uid].first}.")
    end
  rescue Hackatime::Error => e
    Rails.logger.warn("[hackatime] #{e.message}")
    failure("We couldn't link Hackatime. Try again in a minute.")
  end

  private

  # Back to the project's popup, if it's still one of theirs.
  def return_path(project_id)
    project_id && current_user.projects.exists?(project_id) ? projects_path(project: project_id) : projects_path
  end

  def failure(message)
    redirect_to @return_to, alert: message
  end
end
