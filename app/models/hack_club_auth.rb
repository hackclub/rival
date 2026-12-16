require "net/http"

# Client for Hack Club Auth (https://github.com/hackclub/auth), an OpenID
# Connect provider. Builds the authorize URL, exchanges a code for tokens and
# verifies the RS256-signed ID token against the provider's published keys.
module HackClubAuth
  ISSUER = "https://auth.hackclub.com".freeze
  AUTHORIZE_URL = "#{ISSUER}/oauth/authorize".freeze
  TOKEN_URL = "#{ISSUER}/oauth/token".freeze
  JWKS_URL = "#{ISSUER}/oauth/discovery/keys".freeze
  DEFAULT_REDIRECT_URI = "http://localhost:3000/auth/callback".freeze
  SCOPES = %w[ openid profile email phone address birthdate slack_id verification_status ].freeze
  JWKS_CACHE_KEY = "hack_club_auth/jwks".freeze

  class Error < StandardError; end

  module_function

  def client_id = ENV.fetch("HACKCLUB_CLIENT_ID")
  def client_secret = ENV.fetch("HACKCLUB_CLIENT_SECRET")
  def redirect_uri = ENV.fetch("HACKCLUB_REDIRECT_URI", DEFAULT_REDIRECT_URI)

  def authorize_url(state:)
    query = URI.encode_www_form(
      client_id: client_id,
      redirect_uri: redirect_uri,
      response_type: "code",
      scope: SCOPES.join(" "),
      state: state
    )
    "#{AUTHORIZE_URL}?#{query}"
  end

  # Swaps an authorization code for tokens and returns the verified ID token
  # claims as a Hash.
  def sign_in(code)
    tokens = exchange_code(code)
    verify_id_token(tokens.fetch("id_token") { raise Error, "No id_token in the token response" })
  end

  def exchange_code(code)
    response = post_json(TOKEN_URL,
      client_id: client_id,
      client_secret: client_secret,
      redirect_uri: redirect_uri,
      code: code,
      grant_type: "authorization_code")

    raise Error, "Token exchange failed (HTTP #{response.code})" unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body)
  rescue JSON::ParserError
    raise Error, "Token endpoint returned invalid JSON"
  end

  # Checks the signature, issuer, audience and expiry; returns the claims.
  def verify_id_token(id_token, jwks: method(:jwks))
    claims, _header = JWT.decode(id_token, nil, true,
      algorithms: [ "RS256" ],
      jwks: jwks,
      iss: ISSUER, verify_iss: true,
      aud: client_id, verify_aud: true,
      verify_expiration: true, verify_iat: true)
    claims
  rescue JWT::DecodeError => e
    raise Error, "Invalid ID token: #{e.message}"
  end

  # The provider's public keys, cached for an hour. When a token names a key
  # we haven't seen (`kid_not_found`), the JWT gem asks again with
  # `invalidate: true` so a key rotation is picked up straight away.
  def jwks(options = {})
    Rails.cache.delete(JWKS_CACHE_KEY) if options[:kid_not_found] || options[:invalidate]

    keys = Rails.cache.fetch(JWKS_CACHE_KEY, expires_in: 1.hour) do
      response = get(JWKS_URL)
      raise Error, "Couldn't fetch signing keys (HTTP #{response.code})" unless response.is_a?(Net::HTTPSuccess)
      JSON.parse(response.body)
    end
    signing_keys = Array(keys["keys"]).select { |key| key["use"].nil? || key["use"] == "sig" }
    JWT::JWK::Set.new(signing_keys)
  end

  def post_json(url, body)
    uri = URI(url)
    request = Net::HTTP::Post.new(uri, "Content-Type" => "application/json", "Accept" => "application/json")
    request.body = body.to_json
    http(uri) { |h| h.request(request) }
  end

  def get(url)
    uri = URI(url)
    http(uri) { |h| h.request(Net::HTTP::Get.new(uri, "Accept" => "application/json")) }
  end

  def http(uri, &)
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 5, read_timeout: 10, &)
  rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError, OpenSSL::SSL::SSLError => e
    raise Error, "Couldn't reach Hack Club Auth: #{e.class}"
  end
end
