require "test_helper"

class ShoutoutTest < ActiveSupport::TestCase
  setup do
    @fiona = users(:fiona)
    @boss = users(:boss)
    @fiona.update_columns(slack_id: "UFIONA", time_zone: "UTC")
    @boss.update_columns(slack_id: "UBOSS", time_zone: "UTC")
    @bot = projects(:knight_rider)
    @bot.update_columns(hackatime_projects: [ "bot" ])

    @posts = []
    @original_call = Slack.method(:call)
    posts = @posts
    Slack.define_singleton_method(:call) do |method, **params|
      posts << params.merge(method:)
      { "ok" => true, "ts" => "1.#{posts.size}" }
    end
    @original_token = ENV["SLACK_BOT_TOKEN"]
    ENV["SLACK_BOT_TOKEN"] = "xoxb-test"
  end

  teardown do
    Slack.define_singleton_method(:call, @original_call)
    ENV["SLACK_BOT_TOKEN"] = @original_token
  end

  def coded(user, day, seconds = 3600) =
    DailyActivity.create!(user:, day:, hackatime_seconds: { "bot" => seconds }, fetched_at: Time.current)

  def ship = Ship.create!(user: @fiona, project: @bot, name: "Knight Rider", description: "Moves knights.",
                          repo_url: "https://github.com/fiona/knight-rider", demo_url: "https://knight-rider.example.com",
                          hackatime_seconds: 5 * 3600)

  def queued(kind, user: @fiona, key: SecureRandom.hex(4), created_at: Time.current, payload: {})
    Shoutout.create!(kind:, key:, user:, payload:, post_after: created_at, created_at:)
  end

  def posted_text = @posts.flat_map { JSON.parse(it[:blocks]).filter_map { |block| block.dig("text", "text") } }.join("\n")

  # Promotions

  test "reaching Knight is announced once, and Pawn isn't news" do
    travel_to Time.utc(2026, 12, 10, 12) do
      coded(@fiona, Date.new(2026, 12, 8))
      coded(@fiona, Date.new(2026, 12, 9))
      ActivitySync.new(@fiona).recompute
      assert_empty Shoutout.all, "2 days is still a Pawn"

      coded(@fiona, Date.new(2026, 12, 10))
      ActivitySync.new(@fiona).recompute
      ActivitySync.new(@fiona.reload).recompute

      shoutout = Shoutout.sole
      assert_equal [ "promotion", "#{@fiona.id}:knight" ], [ shoutout.kind, shoutout.key ]
      assert_equal({ "piece" => "knight", "days" => 3 }, shoutout.payload)
    end
  end

  test "a piece reached long ago isn't announced when its days fill in late" do
    travel_to Time.utc(2026, 12, 10, 12) do
      (Date.new(2026, 12, 2)..Date.new(2026, 12, 10)).each { coded(@fiona, it) }
      ActivitySync.new(@fiona).recompute

      assert_equal 9, @fiona.reload.streak_days
      assert_empty Shoutout.all, "Bishop was reached on Dec 8, before yesterday"
    end
  end

  test "nobody is recorded without Slack, with a red Hackatime account, or muted" do
    lock_in = LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20)
    assert_equal 1, Shoutout.count
    Shoutout.delete_all

    [ { slack_id: nil }, { hackatime_trust_level: "red" }, { slack_muted: true } ].each do |change|
      @fiona.update_columns(slack_id: "UFIONA", hackatime_trust_level: nil, slack_muted: false, **change)
      Shoutout.lock_in!(lock_in)
      assert_empty Shoutout.all, change.inspect
    end
  end

  test "each thing is recorded once, even inside someone else's transaction" do
    ship = self.ship
    Ship.transaction do
      Shoutout.ship!(ship)
      Shoutout.ship!(ship)
      ship.update!(name: "Still fine") # the transaction wasn't aborted
    end
    assert_equal 1, Shoutout.where(kind: "ship").count
  end

  # The podium

  test "the podium names the top 3 with their prizes and the gap to 4th" do
    people = [ @fiona, @boss ] + 2.times.map { |i| User.create!(hca_id: "ident!p#{i}", slack_id: "UP#{i}") }
    week = Standings.current_week_start - 7
    [ 12, 11, 10.5, 9.75 ].zip(people).each do |hours, user|
      DailyActivity.create!(user:, day: week, seconds: (hours * 3600).round, fetched_at: Time.current)
    end

    travel_to (week + 8).in_time_zone("UTC") + 3.hours do
      Standings.award!(week)
      Standings.award!(week)
      assert_equal 1, Shoutout.where(kind: "podium").count

      people[1].update_columns(slack_muted: true)
      assert Shoutout.post_next!(Time.current + 1.hour)
    end

    text = posted_text
    assert_includes text, "🥇 <@UFIONA> · 12 hours · +20 pawns"
    assert_includes text, "🥈 an anonymous builder · 11 hours · +15 pawns"
    assert_includes text, "🥉 <@UP0> · 10.5 hours · +10 pawns"
    assert_includes text, "<@UP1>"
    assert_includes text, "45 minutes"
    assert_no_match(/Fiona|Hackworth|Orpheus/, text)
  end

  test "an old week's podium, or one nobody really played, isn't announced" do
    week = Standings.current_week_start - 21
    DailyActivity.create!(user: @fiona, day: week, seconds: 20 * 3600, fetched_at: Time.current)
    Standings.award!(week)
    assert_empty Shoutout.all

    last = Standings.current_week_start - 7
    DailyActivity.create!(user: @fiona, day: last, seconds: 59 * 60, fetched_at: Time.current)
    travel_to (last + 8).in_time_zone("UTC") do
      Standings.award!(last)
    end
    assert_empty Shoutout.all
  end

  # Posting

  test "a ship alert has its links and description, and what people typed can't ping anyone" do
    ship = self.ship
    ship.update_columns(name: "<!channel> bot", description: "Beats <@U123> & friends.\n\nTry it.")
    Shoutout.ship!(ship)

    assert Shoutout.post_next!(1.hour.from_now)
    post = @posts.sole
    assert_equal "chat.postMessage", post[:method]
    assert_equal Slack::CHANNEL_ID, post[:channel]
    assert_includes post[:text], "New ship alert!!"

    text = posted_text
    assert_includes text, "&lt;!channel&gt; bot"
    assert_includes text, "Beats &lt;@U123&gt; &amp; friends. Try it."
    assert_includes text, "<https://knight-rider.example.com|▶ Play it>"
    assert_includes text, "<https://github.com/fiona/knight-rider|See the code>"
    assert_not_includes text, "<!channel>"
    assert_equal "posted", Shoutout.sole.state
  end

  test "a ship alert shows the cover as a PNG through the app, and goes without it if Slack can't fetch it" do
    @bot.screenshot.attach(io: file_fixture("cover.png").open, filename: "cover.png", content_type: "image/png")
    Shoutout.ship!(ship)

    posts = @posts
    Slack.define_singleton_method(:call) do |method, **params|
      posts << params.merge(method:)
      params[:blocks].include?("\"image\"") ? { "ok" => false, "error" => "invalid_blocks" } : { "ok" => true, "ts" => "1.2" }
    end

    assert Shoutout.post_next!(1.hour.from_now)
    with_image, without = @posts.map { JSON.parse(it[:blocks]) }
    image = with_image.find { it["type"] == "image" }
    assert_match %r{\Ahttps://rival\.hackclub\.com/rails/active_storage/representations/proxy/.+\.png\z}, image["image_url"]
    assert_equal "Knight Rider's screenshot", image["alt_text"]
    assert_nil without.find { it["type"] == "image" }
    assert_equal "posted", Shoutout.sole.state
  end

  test "posts wait their delay, then go at least 20 minutes apart, the podium and ships first" do
    travel_to Time.utc(2026, 12, 15, 12) do
      lock_in = queued("lock_in", payload: { hours: 20, bonus: 8, project: "Bot" })
      promotion = queued("promotion", user: @boss, payload: { piece: "knight", days: 3 })
      ship_shoutout = queued("ship", payload: { ship_id: ship.id })
      queued("lock_in", created_at: 1.minute.from_now, payload: { hours: 20, bonus: 8, project: "Bot" })

      assert_equal ship_shoutout, Shoutout.post_next!
      assert_nil Shoutout.post_next!(19.minutes.from_now)
      assert_equal promotion, Shoutout.post_next!(31.minutes.from_now)
      assert_equal lock_in, Shoutout.post_next!(62.minutes.from_now)
      assert_equal 3, @posts.size
    end
  end

  test "no more than the daily limit in 24 hours" do
    now = Time.current
    Shoutout::DAILY_LIMIT.times { |i| queued("lock_in", created_at: now - 2.hours).update_columns(state: "posted", posted_at: now - 23.hours + i.minutes) }
    queued("lock_in", payload: { hours: 20, bonus: 8, project: "Bot" })

    assert_nil Shoutout.post_next!(now)
    assert Shoutout.post_next!(now + 2.hours)
  end

  test "old news expires, and someone muted since is skipped without using the turn" do
    stale = queued("lock_in", created_at: 13.hours.ago)
    muted = queued("promotion", user: @boss, payload: { piece: "rook", days: 14 })
    fresh = queued("lock_in", payload: { hours: 30, bonus: 15, project: "Bot" })
    @boss.update_columns(slack_muted: true)

    assert_equal fresh, Shoutout.post_next!
    assert_equal %w[ expired skipped posted ], [ stale, muted, fresh ].map { it.reload.state }
  end

  test "rate limited goes back in line; any other Slack error fails it" do
    shoutout = queued("lock_in", payload: { hours: 20, bonus: 8, project: "Bot" })

    Slack.define_singleton_method(:call) { |*, **| raise Slack::RateLimited }
    assert_nil Shoutout.post_next!
    assert_equal [ "queued", nil ], [ shoutout.reload.state, shoutout.posted_at ]

    Slack.define_singleton_method(:call) { |*, **| { "ok" => false, "error" => "not_in_channel" } }
    assert_nil Shoutout.post_next!
    assert_equal [ "failed", "not_in_channel" ], [ shoutout.reload.state, shoutout.error ]
  end

  test "nothing is claimed while Slack isn't set up" do
    queued("lock_in", payload: { hours: 20, bonus: 8, project: "Bot" })
    ENV["SLACK_BOT_TOKEN"] = nil
    assert_nil Shoutout.post_next!
    assert_equal "queued", Shoutout.sole.state
  end

  test "the wording changes from one post to the next" do
    texts = 4.times.map do |i|
      queued("promotion", payload: { piece: "knight", days: 3 })
      Shoutout.post_next!((i * 40).minutes.from_now)
      @posts.last[:text]
    end
    assert_equal 4, texts.uniq.size
    assert texts.all? { it.include?("<@UFIONA>") && it.include?("Knight") }
  end

  test "promotions say what's next, and nothing outranks a Queen" do
    queued("promotion", payload: { piece: "bishop", days: 7 })
    Shoutout.post_next!
    assert_includes posted_text, "Rook is 7 days away."

    queued("promotion", user: @boss, payload: { piece: "queen", days: 30 })
    Shoutout.post_next!(1.hour.from_now)
    assert_includes posted_text, "Nobody outranks a Queen."
  end
end
