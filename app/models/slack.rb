require "net/http"

# The little of the Slack Web API we use, as the Rival bot (SLACK_BOT_TOKEN):
# adding someone to a channel (needs channels:manage, or groups:write for a
# private channel, and the bot has to be in the channel itself), reading
# their display name (users:read) and posting in #rival or DMing someone, by
# their Slack ID as the channel (chat:write).
module Slack
  CHANNEL_ID = "C0CPP4PGY8J".freeze # #rival
  API_URL = "https://slack.com/api/".freeze
  # Slack allows 80 characters; the leaderboard has room for fewer.
  DISPLAY_NAME_MAX = 40

  class Error < StandardError; end
  class RateLimited < Error; end

  module_function

  def configured? = ENV["SLACK_BOT_TOKEN"].present?

  # True once the person is in the channel, including when they already were.
  # Raises RateLimited when Slack says to slow down, Error for anything else.
  def invite(user_id, channel: CHANNEL_ID)
    body = call("conversations.invite", channel: channel, users: user_id)
    return true if body["ok"] || body["error"] == "already_in_channel"

    raise Error, body["error"].to_s
  end

  # The name they've chosen to be shown as in Slack, or nil if they haven't
  # set one (their real name is never used). Raises RateLimited or Error.
  def display_name(user_id)
    body = call("users.info", user: user_id)
    raise Error, body["error"].to_s unless body["ok"]

    body.dig("user", "profile", "display_name").to_s.strip.first(DISPLAY_NAME_MAX).presence
  end

  # Posts a message; its timestamp (Slack's ID for it). Links and images in it
  # aren't expanded into previews. Raises RateLimited or Error.
  def post(text:, blocks: nil, channel: CHANNEL_ID)
    params = { channel:, text:, unfurl_links: false, unfurl_media: false }
    params[:blocks] = blocks.to_json if blocks
    body = call("chat.postMessage", **params)
    raise Error, body["error"].to_s unless body["ok"]

    body["ts"]
  end

  # Text for a message with Slack's control characters escaped, so what people
  # typed (a project name, say) can't ping the channel or fake a mention.
  def escape(text) = text.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")

  # A link in a message. The address is escaped too, so it can't end the link early.
  def link(url, label)
    url = url.to_s.gsub("|", "%7C").gsub("<", "%3C").gsub(">", "%3E").gsub("&", "&amp;")
    "<#{url}|#{escape(label)}>"
  end

  def mention(slack_id) = "<@#{slack_id}>"

  # One Web API method; its parsed answer, `ok` or not, so callers can read
  # the errors they expect.
  def call(method, **params)
    uri = URI("#{API_URL}#{method}")
    request = Net::HTTP::Post.new(uri, "Authorization" => "Bearer #{ENV.fetch("SLACK_BOT_TOKEN")}")
    request.set_form_data(params)
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 10) { |http| http.request(request) }

    raise RateLimited, "Slack rate limited us" if response.is_a?(Net::HTTPTooManyRequests)
    raise Error, "Slack returned HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

    body = JSON.parse(response.body)
    raise RateLimited, "Slack rate limited us" if body["error"] == "ratelimited"

    body
  rescue JSON::ParserError
    raise Error, "Slack returned invalid JSON"
  rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError, OpenSSL::SSL::SSLError => e
    raise Error, "Couldn't reach Slack: #{e.class}"
  end
end
