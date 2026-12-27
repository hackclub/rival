# Telescreen telling us a project was decided, or a decision taken back (its
# Primary Reviews go by "Robert"). Signed, so there's no sign in. We take only
# which project it's about and ask Telescreen ourselves, so late, repeated or
# out of order deliveries are harmless.
class RobertWebhooksController < ActionController::API
  rate_limit to: 300, within: 1.minute
  before_action :require_signature

  def create
    payload = JSON.parse(request.raw_post)
    return head :bad_request unless payload.is_a?(Hash)

    project_id = payload["projectId"].to_s
    if payload["event"].in?(%w[ outcome.set outcome.cleared ]) && Ship.exists?(telescreen_project_id: project_id)
      SyncTelescreenProjectJob.perform_later(project_id)
    end
    head :no_content # including a ping, and projects we don't know
  rescue JSON::ParserError
    head :bad_request
  end

  private

  def require_signature
    head :unauthorized unless Telescreen.valid_signature?(
      body: request.raw_post,
      timestamp: request.headers["X-Robert-Timestamp"],
      signature: request.headers["X-Robert-Signature"])
  end
end
