require "test_helper"

class JoinSlackChannelJobTest < ActiveJob::TestCase
  setup do
    @old_token = ENV["SLACK_BOT_TOKEN"]
    ENV["SLACK_BOT_TOKEN"] = "xoxb-test"
    @user = users(:fiona)
    @user.update!(slack_id: "U123", slack_channel_joined_at: nil)
    @invited = []
    @original = Slack.method(:invite)
  end

  teardown do
    Slack.define_singleton_method(:invite, @original)
    ENV["SLACK_BOT_TOKEN"] = @old_token
  end

  def answer_with(result)
    invited = @invited
    Slack.define_singleton_method(:invite) do |user_id, **|
      invited << user_id
      raise result if result.is_a?(Exception)
      true
    end
  end

  test "adds them to the channel once and records it" do
    answer_with(true)
    JoinSlackChannelJob.perform_now(@user.id)

    assert_equal [ "U123" ], @invited
    assert_not_nil @user.reload.slack_channel_joined_at

    JoinSlackChannelJob.perform_now(@user.id)
    assert_equal [ "U123" ], @invited
  end

  test "does nothing without a Slack ID or a token" do
    answer_with(true)
    @user.update!(slack_id: nil)
    JoinSlackChannelJob.perform_now(@user.id)

    @user.update!(slack_id: "U123")
    ENV.delete("SLACK_BOT_TOKEN")
    JoinSlackChannelJob.perform_now(@user.id)

    assert_empty @invited
    assert_nil @user.reload.slack_channel_joined_at
  end

  test "a failure leaves them to be tried again at their next sign in" do
    answer_with(Slack::Error.new("not_in_channel"))
    JoinSlackChannelJob.perform_now(@user.id)

    assert_nil @user.reload.slack_channel_joined_at
  end

  test "a rate limit retries the job" do
    answer_with(Slack::RateLimited.new("slow down"))
    assert_enqueued_with(job: JoinSlackChannelJob) { JoinSlackChannelJob.perform_now(@user.id) }
    assert_nil @user.reload.slack_channel_joined_at
  end

  test "a missing user is ignored" do
    assert_nothing_raised { JoinSlackChannelJob.perform_now(0) }
  end
end
