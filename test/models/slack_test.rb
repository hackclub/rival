require "test_helper"

class SlackTest < ActiveSupport::TestCase
  setup { @original = Slack.method(:call) }
  teardown { Slack.define_singleton_method(:call, @original) }

  def slack_says(body)
    Slack.define_singleton_method(:call) { |*, **| body }
  end

  test "the display name is their chosen one, trimmed and capped, never their real name" do
    slack_says("ok" => true, "user" => { "real_name" => "Fiona Hackworth", "profile" => { "display_name" => "  fi  ", "real_name" => "Fiona Hackworth" } })
    assert_equal "fi", Slack.display_name("U1")

    slack_says("ok" => true, "user" => { "real_name" => "Fiona Hackworth", "profile" => { "display_name" => "" } })
    assert_nil Slack.display_name("U1")

    slack_says("ok" => true, "user" => { "profile" => { "display_name" => "x" * 100 } })
    assert_equal Slack::DISPLAY_NAME_MAX, Slack.display_name("U1").size
  end

  test "Slack errors are raised, and being in the channel already is fine" do
    slack_says("ok" => false, "error" => "missing_scope")
    assert_raises(Slack::Error) { Slack.display_name("U1") }
    assert_raises(Slack::Error) { Slack.invite("U1") }

    slack_says("ok" => false, "error" => "already_in_channel")
    assert Slack.invite("U1")
  end
end
