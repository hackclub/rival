require "net/http"

# The little of the Slack Web API we use: adding someone to a channel as the
# Rival bot (SLACK_BOT_TOKEN). The bot needs the channels:manage scope (or
# groups:write for a private channel) and has to be in the channel itself.
module Slack
  CHANNEL_ID = "C0CPP4PGY8J".freeze # #rival
  INVITE_URL = "https://slack.com/api/conversations.invite".freeze

  class Error < StandardError; end
  class RateLimited < Error; end

  module_function

  def configured? = ENV["SLACK_BOT_TOKEN"].present?

  # True once the person is in the channel, including when they already were.
  # Raises RateLimited when Slack says to slow down, Error for anything else.
  def invite(user_id, channel: CHANNEL_ID)
    uri = URI(INVITE_URL)
    request = Net::HTTP::Post.new(uri, "Authorization" => "Bearer #{ENV.fetch("SLACK_BOT_TOKEN")}")
    request.set_form_data(channel: channel, users: user_id)
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 10) { |http| http.request(request) }

    raise RateLimited, "Slack rate limited us" if response.is_a?(Net::HTTPTooManyRequests)
    raise Error, "Slack returned HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

    body = JSON.parse(response.body)
    return true if body["ok"] || body["error"] == "already_in_channel"
    raise RateLimited, "Slack rate limited us" if body["error"] == "ratelimited"
    raise Error, body["error"].to_s
  rescue JSON::ParserError
    raise Error, "Slack returned invalid JSON"
  rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError, OpenSSL::SSL::SSLError => e
    raise Error, "Couldn't reach Slack: #{e.class}"
  end
end
