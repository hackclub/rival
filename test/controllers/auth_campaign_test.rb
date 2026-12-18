require "test_helper"

class AuthCampaignTest < ActionDispatch::IntegrationTest
  setup do
    @events = []
    @original_capture = PostHog.method(:capture)
    events = @events
    PostHog.define_singleton_method(:capture) { |**event| events << event }
  end

  teardown do
    PostHog.define_singleton_method(:capture, @original_capture)
  end

  test "sign-up carries the campaign the visitor arrived by" do
    get "/", params: { utm_source: "slack", utm_campaign: "launch-week", utm_evil: "x", ignored: "y" }
    sign_in_as sub: "ident!campaign-new"

    signed_up = @events.find { |e| e[:event] == "signed_up" }
    assert_equal({ "utm_source" => "slack", "utm_campaign" => "launch-week" }, signed_up[:properties].except(:environment).stringify_keys)
  end

  test "the first campaign wins over a later one" do
    get "/", params: { utm_source: "slack" }
    get "/", params: { utm_source: "email" }
    sign_in_as sub: "ident!campaign-first"

    signed_up = @events.find { |e| e[:event] == "signed_up" }
    assert_equal "slack", signed_up[:properties]["utm_source"]
  end

  test "no campaign means no campaign properties" do
    sign_in_as sub: "ident!campaign-none"
    signed_up = @events.find { |e| e[:event] == "signed_up" }
    assert_equal({}, signed_up[:properties])
  end

  test "values are trimmed and capped at 100 characters" do
    get "/", params: { utm_campaign: " #{'a' * 150} " }
    sign_in_as sub: "ident!campaign-long"
    signed_up = @events.find { |e| e[:event] == "signed_up" }
    assert_equal 100, signed_up[:properties]["utm_campaign"].length
  end
end
