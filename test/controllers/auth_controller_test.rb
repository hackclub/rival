require "test_helper"

class AuthControllerTest < ActionDispatch::IntegrationTest
  ENV_KEYS = %w[ HACKCLUB_CLIENT_ID HACKCLUB_CLIENT_SECRET HACKCLUB_REDIRECT_URI ].freeze
  KEY = OpenSSL::PKey::RSA.generate(2048)
  JWK = JWT::JWK.new(KEY, kid: "test-key")

  setup do
    @old_env = ENV.to_h.slice(*ENV_KEYS)
    ENV["HACKCLUB_CLIENT_ID"] = "abc123"
    ENV["HACKCLUB_CLIENT_SECRET"] = "shh"
    ENV.delete("HACKCLUB_REDIRECT_URI")
    @stubs = []
    stub HackClubAuth, :jwks, ->(_options = {}) { JWT::JWK::Set.new(JWK) }
  end

  teardown do
    @stubs.reverse_each { |mod, name, original| mod.define_singleton_method(name, original) }
    ENV_KEYS.each { |k| ENV.delete(k) }
    ENV.update(@old_env)
  end

  # Login ------------------------------------------------------------------

  test "login redirects to Hack Club Auth with the OAuth parameters" do
    get login_path

    assert_response :redirect
    uri = URI.parse(response.location)
    assert_equal "https://auth.hackclub.com/oauth/authorize", uri.to_s.split("?").first
    params = Rack::Utils.parse_query(uri.query)
    assert_equal "abc123", params["client_id"]
    assert_equal HackClubAuth::DEFAULT_REDIRECT_URI, params["redirect_uri"]
    assert_equal "code", params["response_type"]
    assert_equal HackClubAuth::SCOPES.join(" "), params["scope"]
    assert_equal 48, params["state"].length
  end

  test "the redirect URI can be set from the environment" do
    ENV["HACKCLUB_REDIRECT_URI"] = "https://rival.example/auth/callback"

    get login_path

    assert_equal "https://rival.example/auth/callback", redirect_params["redirect_uri"]
  end

  test "sign in, start building and start playing all go to login when signed out" do
    get root_path

    assert_select ".site-header a[href='#{login_path}'][data-turbo=false]", text: /Sign in/
    assert_select ".hero a.btn--primary[href='#{login_path}'][data-turbo=false]", text: /Start building/
    assert_select ".site-footer a[href='#{login_path}'][data-turbo=false]", text: /Start playing/
  end

  # Callback ---------------------------------------------------------------

  test "callback exchanges the code, verifies the ID token and signs in" do
    sent = nil
    stub HackClubAuth, :post_json, ->(url, body) { sent = [ url, body ]; token_response(id_token) }

    state = start_login
    get auth_callback_path, params: { code: "the-code", state: state }

    assert_redirected_to projects_path
    assert_equal "https://auth.hackclub.com/oauth/token", sent[0]
    assert_equal({ client_id: "abc123", client_secret: "shh", redirect_uri: HackClubAuth::DEFAULT_REDIRECT_URI,
                   code: "the-code", grant_type: "authorization_code" }, sent[1])

    follow_redirect!
    assert_response :success
    assert_select "h1", text: "Hey, Fiona."

    get root_path
    assert_redirected_to projects_path
  end

  test "signing in queues the Slack channel join until it has worked" do
    assert_enqueued_with(job: JoinSlackChannelJob) { sign_in_as sub: "ident!slacker", slack_id: "U999" }
    user = User.find_by!(hca_id: "ident!slacker")

    delete logout_path
    user.update!(slack_channel_joined_at: Time.current)
    assert_no_enqueued_jobs(only: JoinSlackChannelJob) { sign_in_as sub: "ident!slacker", slack_id: "U999" }

    assert_no_enqueued_jobs(only: JoinSlackChannelJob) { sign_in_as sub: "ident!noslack" }
  end

  test "signing in refreshes their Slack display name, if they have a Slack ID" do
    assert_enqueued_with(job: SyncSlackDisplayNameJob) { sign_in_as sub: "ident!slacker", slack_id: "U999" }

    delete logout_path
    assert_no_enqueued_jobs(only: SyncSlackDisplayNameJob) { sign_in_as sub: "ident!noslack" }
  end

  test "callback rejects a missing or wrong state" do
    stub HackClubAuth, :post_json, ->(*) { flunk "must not exchange the code" }

    start_login
    get auth_callback_path, params: { code: "the-code", state: "forged" }
    assert_response :bad_request

    get auth_callback_path, params: { code: "the-code" }
    assert_response :bad_request
    assert_not signed_in?
  end

  test "a state can only be used once" do
    stub HackClubAuth, :post_json, ->(*) { token_response(id_token) }
    state = start_login
    get auth_callback_path, params: { code: "c", state: state }
    delete logout_path

    get auth_callback_path, params: { code: "c", state: state }
    assert_response :bad_request
  end

  test "callback shows an error the provider sent back" do
    state = start_login
    get auth_callback_path, params: { error: "access_denied", error_description: "The user said no", state: state }

    assert_response :bad_request
    assert_select "[role=alert]", text: /The user said no/
  end

  test "callback fails safely when the token exchange fails" do
    stub HackClubAuth, :post_json, ->(*) { Net::HTTPUnauthorized.new("1.1", "401", "Unauthorized") }

    get auth_callback_path, params: { code: "c", state: start_login }

    assert_response :bad_request
    assert_select "[role=alert]", text: /couldn't sign you in/
    assert_not signed_in?
  end

  # ID token verification -----------------------------------------------------

  test "ID tokens must be signed by Hack Club Auth, for us, and unexpired" do
    assert_equal "ident!abc", HackClubAuth.verify_id_token(id_token)["sub"]

    {
      "wrong audience" => id_token(aud: "someone-else"),
      "wrong issuer" => id_token(iss: "https://evil.example"),
      "expired" => id_token(exp: 1.minute.ago.to_i),
      "other key" => JWT.encode(claims, OpenSSL::PKey::RSA.generate(2048), "RS256", kid: "test-key"),
      "unsigned" => JWT.encode(claims, nil, "none")
    }.each do |what, token|
      assert_raises(HackClubAuth::Error, what) { HackClubAuth.verify_id_token(token) }
    end
  end

  # Logout -----------------------------------------------------------------

  test "logout signs out" do
    sign_in

    delete logout_path
    assert_redirected_to root_path

    get projects_path
    assert_redirected_to login_path
  end

  private

  def claims(**overrides)
    { iss: HackClubAuth::ISSUER, aud: "abc123", sub: "ident!abc", iat: Time.now.to_i, exp: 5.minutes.from_now.to_i,
      name: "Fiona Hackworth", given_name: "Fiona", email: "fiona@example.com", email_verified: true }.merge(overrides)
  end

  def id_token(**overrides) = JWT.encode(claims(**overrides), KEY, "RS256", kid: JWK.kid)

  def token_response(token)
    Net::HTTPOK.new("1.1", "200", "OK").tap do |res|
      res.instance_variable_set(:@read, true)
      res.instance_variable_set(:@body, { access_token: "idntk.x", token_type: "Bearer", id_token: token }.to_json)
    end
  end

  def start_login
    get login_path
    redirect_params["state"]
  end

  def sign_in
    stub HackClubAuth, :post_json, ->(*) { token_response(id_token) }
    get auth_callback_path, params: { code: "c", state: start_login }
    assert_redirected_to projects_path
  end

  def signed_in?
    get projects_path
    response.successful?
  end

  def redirect_params = Rack::Utils.parse_query(URI.parse(response.location).query)

  def stub(mod, name, impl)
    @stubs << [ mod, name, mod.method(name) ]
    mod.define_singleton_method(name) { |*args| impl.call(*args) }
  end

  test "sign in asks for the phone and birthdate too" do
    ENV["HACKCLUB_CLIENT_ID"] ||= "test-client"
    scopes = Rack::Utils.parse_query(URI.parse(HackClubAuth.authorize_url(state: "s")).query)["scope"].split
    assert_includes scopes, "phone"
    assert_includes scopes, "birthdate"
  end
end
