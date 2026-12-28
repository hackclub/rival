require "test_helper"

class NotifyShipApprovedJobTest < ActiveJob::TestCase
  setup do
    @maker = users(:fiona)
    @maker.update_columns(slack_id: "U123")
    @ship = Ship.create!(user: @maker, project: projects(:knight_rider), name: "Knight <!channel>", description: "d", repo_url: "https://github.com/x/y",
                         demo_url: "https://example.com", hackatime_seconds: 37_800, streak_bonus_pawns: 3, status: "approved",
                         approved_seconds: 36_000, hour_pawns: 10)
    @sent = sent = []
    @post, @configured = Slack.method(:post), Slack.method(:configured?)
    Slack.define_singleton_method(:configured?) { true }
    Slack.define_singleton_method(:post) { |**message| sent << message }
  end

  teardown do
    Slack.define_singleton_method(:post, @post)
    Slack.define_singleton_method(:configured?, @configured)
  end

  test "DMs the maker what it paid, with their words escaped" do
    NotifyShipApprovedJob.perform_now(@ship.id, 8)
    message = @sent.sole
    assert_equal "U123", message[:channel]
    assert_includes message[:blocks].first[:text][:text], "*Knight &lt;!channel&gt;*"
    assert_match "13 pawns", message[:text]
    assert_match "3 from streak", message[:text]
    assert_match "8 more", message[:text]
    actions = message[:blocks].last
    assert_equal [ "Start a new project", "Spend your pawns" ], actions[:elements].map { it[:text][:text] }
    assert_equal "https://rival.hackclub.com/shop", actions[:elements].last[:url]
  end

  test "a ship that paid nothing gets one button, and different copy comes up" do
    @ship.update_columns(streak_bonus_pawns: 0, hackatime_seconds: 600, approved_seconds: 600, hour_pawns: 0)
    openers = Array.new(30) { NotifyShipApprovedJob.new.send(:message, @ship.reload, 0).first }.uniq
    assert_operator openers.size, :>, 1
    _, blocks = NotifyShipApprovedJob.new.send(:message, @ship, 0)
    assert_equal [ "Start a new project" ], blocks.last[:elements].map { it[:text][:text] }
  end

  test "says nothing to someone muted, without Slack or banned, or about a ship that isn't approved" do
    [ { slack_muted: true }, { slack_id: nil }, { banned_at: Time.current } ].each do |change|
      @maker.update_columns(slack_id: "U123", slack_muted: false, banned_at: nil)
      @maker.update_columns(change)
      NotifyShipApprovedJob.perform_now(@ship.id)
    end
    @maker.update_columns(slack_id: "U123", slack_muted: false, banned_at: nil)
    @ship.update_columns(status: "rejected")
    NotifyShipApprovedJob.perform_now(@ship.id)
    assert_empty @sent
  end

  test "a failed message is dropped, not raised" do
    Slack.define_singleton_method(:post) { |**| raise Slack::Error, "channel_not_found" }
    assert_nothing_raised { NotifyShipApprovedJob.perform_now(@ship.id) }
  end
end
