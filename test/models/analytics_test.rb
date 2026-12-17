require "test_helper"

class AnalyticsTest < ActiveSupport::TestCase
  setup { @user = User.first || flunk("needs a user fixture") }

  test "keys events by database id only and sends nothing when PostHog isn't started" do
    captured = nil
    with_capture(->(**event) { captured = event }) { Analytics.track(@user, "order_placed", price: 5) }

    assert_equal @user.id.to_s, captured[:distinct_id]
    assert_equal "order_placed", captured[:event]
    assert_equal({ price: 5 }, captured[:properties])
    assert_nothing_raised { Analytics.track(@user, "signed_in") } # no token in test: a no-op
  end

  test "refuses unknown events" do
    assert_raises(ArgumentError) { Analytics.track(@user, "signed_inn") }
  end

  test "a failing client never breaks the request" do
    with_capture(->(**) { raise "down" }) do
      assert_nothing_raised { Analytics.track(@user, "signed_in") }
    end
  end

  test "distinct id contains no personal details" do
    assert_equal @user.id.to_s, @user.posthog_distinct_id
  end

  private

  def with_capture(callable)
    PostHog.singleton_class.alias_method :__real_capture, :capture
    PostHog.define_singleton_method(:capture) { |**args| callable.call(**args) }
    yield
  ensure
    PostHog.singleton_class.alias_method :capture, :__real_capture
    PostHog.singleton_class.remove_method :__real_capture
  end
end
