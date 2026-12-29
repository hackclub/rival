require "test_helper"

class NotifyShipSentBackJobTest < ActiveJob::TestCase
  setup do
    @maker = users(:fiona)
    @maker.update_columns(slack_id: "U123")
    @ship = Ship.create!(user: @maker, project: projects(:knight_rider), name: "Knight <Rider>", description: "d", repo_url: "https://github.com/x/y",
                         demo_url: "https://example.com", hackatime_seconds: 3600)
    @sent = sent = []
    @post, @configured = Slack.method(:post), Slack.method(:configured?)
    Slack.define_singleton_method(:configured?) { true }
    Slack.define_singleton_method(:post) { |**message| sent << message }
  end

  teardown do
    Slack.define_singleton_method(:post, @post)
    Slack.define_singleton_method(:configured?, @configured)
  end

  test "sending it back DMs the note, escaped, with a button to the project" do
    perform_enqueued_jobs { @ship.request_changes!(users(:boss), note: "Fix <!channel>\nand the demo") }
    message = @sent.sole
    assert_equal "U123", message[:channel]
    assert_includes message[:text], "Knight &lt;Rider&gt; needs a few changes"
    assert_includes message[:text], "> Fix &lt;!channel&gt;\n> and the demo"
    assert_equal "#{Program::URL}/projects?project=#{@ship.project_id}", message[:blocks].last[:elements].sole[:url]
  end

  test "rejecting it DMs the note" do
    perform_enqueued_jobs { @ship.reject!(users(:boss), note: "Not a bot.") }
    assert_includes @sent.sole[:text], "wasn't approved.\n> Not a bot."
  end

  test "a very long note still fits in a Slack block" do
    perform_enqueued_jobs { @ship.reject!(users(:boss), note: "&" * 1_000) }
    assert_operator @sent.sole[:blocks].first[:text][:text].length, :<=, 3_000
  end

  test "says nothing to someone muted, or about a ship still in review" do
    NotifyShipSentBackJob.perform_now(@ship.id)
    @maker.update_columns(slack_muted: true)
    perform_enqueued_jobs { @ship.reload.reject!(users(:boss), note: "No.") }
    assert_empty @sent
  end
end
