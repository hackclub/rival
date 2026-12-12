# Adds someone to the #rival Slack channel the first time they sign in. Once
# it has worked it's not tried again; if it fails (their Slack ID is stale, the
# bot isn't in the channel yet) it's tried again the next time they sign in.
class JoinSlackChannelJob < ApplicationJob
  queue_as :default

  retry_on Slack::RateLimited, wait: 30.seconds, attempts: 3

  def perform(user_id)
    user = User.find_by(id: user_id)
    return unless user&.needs_slack_channel?
    return Rails.logger.info("[slack] SLACK_BOT_TOKEN not set, not adding user #{user.id} to #{Slack::CHANNEL_ID}") unless Slack.configured?

    Slack.invite(user.slack_id)
    user.update_column(:slack_channel_joined_at, Time.current)
  rescue Slack::RateLimited
    raise
  rescue Slack::Error => e
    # Not logging the Slack ID; the user id is enough to find them.
    Rails.logger.warn("[slack] adding user #{user&.id} to #{Slack::CHANNEL_ID} failed: #{e.message}")
  end
end
