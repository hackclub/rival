require "net/http"

# Client for Hackatime (https://hackatime.hackclub.com/docs/oauth/oauth-apps).
# Linking: builds the authorize URL (with PKCE), swaps the code for a token
# and asks who it belongs to. Tokens are long-lived (no refresh). Then lists
# the projects someone started since START_DATE, with the token.
module Hackatime
  SITE = "https://hackatime.hackclub.com".freeze
  AUTHORIZE_URL = "#{SITE}/oauth/authorize".freeze
  TOKEN_URL = "#{SITE}/oauth/token".freeze
  ME_URL = "#{SITE}/api/v1/authenticated/me".freeze
  PROJECTS_URL = "#{SITE}/api/v1/authenticated/projects".freeze
  ADMIN_USERS_URL = "#{SITE}/api/admin/v1/user/info_batch".freeze
  # What each trust level means, for reviewers (never the person themselves).
  TRUST_LABELS = {
    "red" => "Hackatime doesn't trust their hours",
    "yellow" => "Hackatime has doubts about their hours",
    "blue" => "Hackatime hasn't scored them yet",
    "green" => "Hackatime trusts their hours"
  }.freeze
  # Only projects started on or after this day count (UTC).
  START_DATE = Date.new(2026, 12, 1)
  DEFAULT_REDIRECT_URI = "http://localhost:3000/hackatime/callback".freeze
  # `read` is for listing projects and hours later.
  SCOPES = %w[ profile read ].freeze

  # Who a token belongs to, and Hackatime's trust level for them ("red",
  # "yellow", "blue", "green", or nil if it didn't say).
  Identity = Data.define(:uid, :trust_level)

  # A project on Hackatime and the time logged on it.
  TrackedProject = Data.define(:name, :seconds) do
    def hours = (seconds / 3600.0).round(1)
  end

  class Error < StandardError; end
  # Hackatime stopped accepting the token (revoked on their side): link again.
  class Expired < Error; end

  module_function

  def client_id = ENV.fetch("HACKATIME_CLIENT_ID")
  def client_secret = ENV.fetch("HACKATIME_CLIENT_SECRET")
  def redirect_uri = ENV.fetch("HACKATIME_REDIRECT_URI", DEFAULT_REDIRECT_URI)

  # A PKCE verifier (kept in the session) and the challenge sent with it.
  def pkce_pair
    verifier = SecureRandom.urlsafe_base64(48)
    [ verifier, Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false) ]
  end

  def authorize_url(state:, code_challenge:)
    query = URI.encode_www_form(
      client_id: client_id,
      redirect_uri: redirect_uri,
      response_type: "code",
      scope: SCOPES.join(" "),
      state: state,
      code_challenge: code_challenge,
      code_challenge_method: "S256"
    )
    "#{AUTHORIZE_URL}?#{query}"
  end

  # Swaps the code for a token, then asks Hackatime who it belongs to.
  # Returns [token, Identity].
  def link(code, code_verifier:)
    token = exchange_code(code, code_verifier:)
    [ token, identity(token) ]
  end

  def exchange_code(code, code_verifier:)
    uri = URI(TOKEN_URL)
    request = Net::HTTP::Post.new(uri, "Accept" => "application/json")
    request.set_form_data(
      client_id: client_id,
      client_secret: client_secret,
      redirect_uri: redirect_uri,
      code: code,
      code_verifier: code_verifier,
      grant_type: "authorization_code")
    response = http(uri) { it.request(request) }
    raise Error, "Token exchange failed (HTTP #{response.code})" unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body)["access_token"].presence or raise Error, "No access_token in the token response"
  rescue JSON::ParserError
    raise Error, "Token endpoint returned invalid JSON"
  end

  def identity(token)
    uri = URI(ME_URL)
    response = http(uri) { it.get(uri.request_uri, "Authorization" => "Bearer #{token}", "Accept" => "application/json") }
    raise Expired if response.is_a?(Net::HTTPUnauthorized)
    raise Error, "Couldn't read the Hackatime account (HTTP #{response.code})" unless response.is_a?(Net::HTTPSuccess)

    me = JSON.parse(response.body)
    raise Error, "Hackatime didn't say who the account is" if me["id"].blank?

    Identity.new(uid: me["id"].to_s, trust_level: me.dig("trust_factor", "trust_level").presence&.to_s)
  rescue JSON::ParserError
    raise Error, "Hackatime returned invalid JSON"
  end

  # How far Hackatime trusts them right now. Asked with the admin key if there
  # is one (HACKATIME_ADMIN_API_KEY, only ever read with; it works even once
  # their own link has stopped), otherwise with their own token. Raises Error
  # rather than answer nil, so no answer never passes for a clean one.
  def trust_level(user)
    raise Expired, "They haven't linked Hackatime" if user.hackatime_uid.blank?

    level = if (key = ENV["HACKATIME_ADMIN_API_KEY"].presence)
      admin_trust_level(user.hackatime_uid, key)
    else
      raise Expired, "They haven't linked Hackatime" unless user.hackatime_linked?
      identity(user.hackatime_access_token).trust_level
    end
    level or raise Error, "Hackatime didn't give a trust level"
  end

  def admin_trust_level(uid, key)
    uri = URI(ADMIN_USERS_URL)
    uri.query = URI.encode_www_form(ids: uid)
    response = http(uri) { it.get(uri.request_uri, "Authorization" => "Bearer #{key}", "Accept" => "application/json") }
    raise Error, "Hackatime's admin API answered HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

    found = Array(JSON.parse(response.body)["users"]).find { it["id"].to_s == uid.to_s }
    found && found["trust_level"].presence&.to_s
  rescue JSON::ParserError
    raise Error, "Hackatime returned invalid JSON"
  end

  # The projects they started on or after START_DATE, most time first. Asked
  # twice: everything they've logged, and what they'd logged before the start,
  # so a project with any time before then is left out. Cached for a few
  # minutes; `refresh` asks again.
  def projects(user, refresh: false)
    raise Expired unless user.hackatime_linked?

    Rails.cache.fetch([ "hackatime/projects", user.hackatime_uid, START_DATE ], expires_in: 5.minutes, force: refresh) do
      token = user.hackatime_access_token
      # Only time before the start counts against a project: Hackatime also lists names with 0 seconds there.
      started_before = tracked_projects(token, end_date: START_DATE.iso8601).select { it.seconds.positive? }.to_set(&:name)
      tracked_projects(token).reject { started_before.include?(it.name) || it.seconds <= 0 }
    end
  rescue Expired
    user.unlink_hackatime! # so they're asked to link again
    raise
  end

  # Seconds on each Hackatime project between two times, e.g. one day in
  # their time zone: { "name" => seconds }, projects with no time left out.
  def seconds_by_project(user, from:, to:)
    raise Expired unless user.hackatime_linked?

    tracked_projects(user.hackatime_access_token, start: from.iso8601, end: to.iso8601)
      .select { it.seconds.positive? }.to_h { [ it.name, it.seconds ] }
  rescue Expired
    user.unlink_hackatime!
    raise
  end

  def forget(user) = Rails.cache.delete([ "hackatime/projects", user.hackatime_uid, START_DATE ])

  def tracked_projects(token, **filters)
    uri = URI(PROJECTS_URL)
    uri.query = URI.encode_www_form(filters) if filters.any?
    response = http(uri) { it.get(uri.request_uri, "Authorization" => "Bearer #{token}", "Accept" => "application/json") }
    raise Expired if response.is_a?(Net::HTTPUnauthorized)
    raise Error, "Couldn't list Hackatime projects (HTTP #{response.code})" unless response.is_a?(Net::HTTPSuccess)

    Array(JSON.parse(response.body)["projects"]).filter_map do |project|
      name = project["name"].to_s
      TrackedProject.new(name:, seconds: project["total_seconds"].to_i) if name.present?
    end
  rescue JSON::ParserError
    raise Error, "Hackatime returned invalid JSON"
  end

  def http(uri, &)
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 5, read_timeout: 10, &)
  rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError, OpenSSL::SSL::SSLError => e
    raise Error, "Couldn't reach Hackatime: #{e.class}"
  end
end
