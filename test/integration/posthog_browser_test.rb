require "test_helper"

class PosthogBrowserTest < ActionDispatch::IntegrationTest
  teardown { Rails.configuration.x.posthog_token = nil }

  test "no browser script without a token" do
    get root_path
    assert_response :success
    assert_no_match "posthog.init", response.body
  end

  test "browser script loads with a token, and admin pages are kept out" do
    Rails.configuration.x.posthog_token = "phc_test"
    get root_path
    assert_match "posthog.init(\"phc_test\"", response.body
    assert_match "maskAllInputs: true", response.body
    assert_match 'location.pathname.startsWith("/admin") ? null : event', response.body
  end

  test "session cookie fills in the session header, and ignores junk" do
    Rails.configuration.x.posthog_token = "phc_test"
    seen = nil
    app = PosthogSessionCookie.new(->(env) { seen = env[PosthogSessionCookie::HEADER]; [ 200, {}, [] ] })
    cookie = ->(value) { { "HTTP_COOKIE" => "ph_phc_test_posthog=#{Rack::Utils.escape(value)}" } }

    app.call(Rack::MockRequest.env_for("/", cookie.({ "$sesid" => [ (Time.current.to_f * 1000).to_i, "abc", 0 ] }.to_json)))
    assert_equal "abc", seen

    app.call(Rack::MockRequest.env_for("/", cookie.({ "$sesid" => [ 1.hour.ago.to_i * 1000, "old", 0 ] }.to_json)))
    assert_nil seen

    app.call(Rack::MockRequest.env_for("/", cookie.("not json")))
    assert_nil seen
  end
end
