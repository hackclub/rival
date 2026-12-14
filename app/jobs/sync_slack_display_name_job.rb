# Keeps someone's Slack display name (what the leaderboard shows) up to date:
# fetched when they sign in, and for everyone who hasn't got one by
# rival:sync_slack_names. If it can't be fetched (no users:read scope yet,
# a stale Slack ID) what we have is kept.
class SyncSlackDisplayNameJob < ApplicationJob
  queue_as :default

  retry_on Slack::RateLimited, wait: 30.seconds, attempts: 3

  def perform(user_id)
    user = User.find_by(id: user_id)
    return unless user&.slack_id.present? && Slack.configured?

    name = Slack.display_name(user.slack_id)
    user.update_columns(slack_display_name: name) unless user.slack_display_name == name
  rescue Slack::RateLimited
    raise
  rescue Slack::Error => e
    # Not logging the Slack ID; the user id is enough to find them.
    Rails.logger.warn("[slack] fetching the display name of user #{user&.id} failed: #{e.message}")
  end
end
