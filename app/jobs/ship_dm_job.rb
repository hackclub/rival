# Base for Mr. P's DMs to a maker about their ship. Not someone who's muted him
# (User#slack_muted), is banned or has no Slack. It's only news: if Slack won't
# take it, it's dropped, and only a rate limit is tried again, since anything
# else might have arrived and would be sent twice.
class ShipDmJob < ApplicationJob
  queue_as :default

  retry_on Slack::RateLimited, wait: 30.seconds, attempts: 5

  private

  # `body` is Slack markdown; `buttons` are [ label, path on Rival ].
  def dm(ship, body, buttons)
    user = ship.user
    return unless Slack.configured? && user.slack_id.present? && !user.slack_muted? && !user.banned?

    elements = buttons.map { |label, path| { type: "button", text: { type: "plain_text", text: label }, url: "#{Program::URL}#{path}" } }
    Slack.post(channel: user.slack_id, text: body.delete("*"),
               blocks: [ { type: "section", text: { type: "mrkdwn", text: body } }, { type: "actions", elements: } ])
  rescue Slack::RateLimited
    raise
  rescue Slack::Error => e
    Rails.logger.warn("[slack] telling user #{ship.user_id} about ship #{ship.id} failed: #{e.message}")
  end
end
