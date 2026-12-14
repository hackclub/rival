require "test_helper"

class SyncSlackDisplayNameJobTest < ActiveJob::TestCase
  setup do
    @old_token = ENV["SLACK_BOT_TOKEN"]
    ENV["SLACK_BOT_TOKEN"] = "xoxb-test"
    @user = users(:fiona)
    @user.update!(slack_id: "U123", slack_display_name: nil)
    @original = Slack.method(:display_name)
  end

  teardown do
    Slack.define_singleton_method(:display_name, @original)
    ENV["SLACK_BOT_TOKEN"] = @old_token
  end

  def answer_with(result)
    Slack.define_singleton_method(:display_name) do |_user_id|
      raise result if result.is_a?(Exception)
      result
    end
  end

  test "stores their Slack display name, which the leaderboard then shows" do
    answer_with("fi")
    SyncSlackDisplayNameJob.perform_now(@user.id)

    assert_equal "fi", @user.reload.slack_display_name
    assert_equal "fi", @user.display_name
  end

  test "a changed or cleared name replaces the old one" do
    @user.update!(slack_display_name: "old")
    answer_with("new")
    SyncSlackDisplayNameJob.perform_now(@user.id)
    assert_equal "new", @user.reload.slack_display_name

    answer_with(nil)
    SyncSlackDisplayNameJob.perform_now(@user.id)
    assert_nil @user.reload.slack_display_name
    assert_equal "Fiona H.", @user.display_name, "falls back to first name and last initial"
  end

  test "a Slack failure keeps what we have, and rate limits are retried" do
    @user.update!(slack_display_name: "kept")
    answer_with(Slack::Error.new("missing_scope"))
    SyncSlackDisplayNameJob.perform_now(@user.id)
    assert_equal "kept", @user.reload.slack_display_name

    answer_with(Slack::RateLimited.new("slow down"))
    assert_enqueued_with(job: SyncSlackDisplayNameJob) { SyncSlackDisplayNameJob.perform_now(@user.id) }
  end

  test "does nothing without a Slack ID or token, or for someone who's gone" do
    answer_with("fi")

    @user.update!(slack_id: nil)
    SyncSlackDisplayNameJob.perform_now(@user.id)
    assert_nil @user.reload.slack_display_name

    @user.update!(slack_id: "U123")
    ENV["SLACK_BOT_TOKEN"] = nil
    SyncSlackDisplayNameJob.perform_now(@user.id)
    assert_nil @user.reload.slack_display_name

    assert_nothing_raised { SyncSlackDisplayNameJob.perform_now(0) }
  end
end
