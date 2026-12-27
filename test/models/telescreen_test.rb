require "test_helper"

class TelescreenTest < ActiveSupport::TestCase
  test "never calls out from tests or an unmarked development machine" do
    assert_not Telescreen.configured?
    assert_raises(Telescreen::Error) { Telescreen.project("tele-1") }

    environment = Rails.env
    key, allow = ENV["ROBERT_API_KEY"], ENV["TELESCREEN_ALLOW_DEV"]
    ENV["ROBERT_API_KEY"], ENV["TELESCREEN_ALLOW_DEV"] = "ysws_test", nil
    Rails.env = "development"
    assert_not Telescreen.configured?
    ENV["TELESCREEN_ALLOW_DEV"] = "1"
    assert Telescreen.configured?
    Rails.env = "production"
    ENV["TELESCREEN_ALLOW_DEV"] = nil
    assert Telescreen.configured?
    ENV["ROBERT_API_KEY"] = nil
    assert_not Telescreen.configured?
  ensure
    Rails.env = environment
    ENV["ROBERT_API_KEY"], ENV["TELESCREEN_ALLOW_DEV"] = key, allow
  end

  test "submits a ship with the time it covers" do
    ship = Ship.create!(user: users(:fiona), project: projects(:knight_rider), name: "Knight Rider", description: "d",
                        repo_url: "https://github.com/x/y", demo_url: "https://example.com", hackatime_projects: [ "knight-rider" ],
                        hackatime_seconds: 5_400, created_at: Time.utc(2026, 12, 20, 9))
    ship.user.update_columns(hackatime_uid: "42", slack_id: "U123")

    stub_telescreen(->(*) { [ 201, { id: "tele-1", created: true } ] }) do |requests|
      assert_equal "tele-1", Telescreen.submit(ship)
      method, path, body = requests.sole
      assert_equal [ "POST", "/projects" ], [ method, path ]
      assert_equal({
        "externalId" => "rival-dev-ship-#{ship.id}", "name" => "Knight Rider", "kind" => "hackatime",
        "codeUrl" => "https://github.com/x/y", "demoUrl" => "https://example.com",
        "submitter" => { "hackatimeId" => 42, "slackId" => "U123" }, "hackatimeProjects" => [ "knight-rider" ],
        "window" => { "start" => "2026-12-01T00:00:00Z", "end" => "2026-12-20T09:00:00Z" }
      }, body)

      ship.reviews.create!(action: "fraud_withdrawn")
      Telescreen.submit(ship)
      assert_equal "rival-dev-ship-#{ship.id}-2", requests.last.last["externalId"], "a withdrawn id can't be used again"
    end
  end

  test "what a project's state and result mean" do
    { { state: "awaiting_review" } => :waiting,
      { state: "awaiting_review", result: "pass" } => :passed,
      { state: "awaiting_review", result: "pass_with_deduction" } => :passed,
      { state: "awaiting_review", result: "could_not_review" } => :passed,
      { state: "awaiting_review", result: "fraud" } => :waiting, # a flag still needs a second reviewer
      { state: "pending_rejection" } => :waiting,
      { state: "decided", result: "pass", outcome: "approved" } => :passed,
      { state: "decided", result: "fraud", outcome: "rejected" } => :rejected,
      { state: "decided", result: "pass", outcome: "rejected" } => :rejected,
      { state: "withdrawn" } => :withdrawn,
      { state: "awaiting_review", result: "brand_new_result" } => :waiting,
      { state: "brand_new_state", result: "pass" } => :waiting
    }.each { |attributes, verdict| assert_equal verdict, Telescreen.parse(telescreen_project(**attributes)).verdict, attributes.inspect }
  end

  test "notes are dropped until they're known to be fine to share" do
    project = telescreen_project(result: "pass")
    stub_telescreen { assert_nil Telescreen.parse(project).note }
    stub_telescreen(env: { "ROBERT_SHARED_JUSTIFICATION" => "1" }) { assert_equal "secret intel", Telescreen.parse(project).note }
  end

  test "hours to take off, however they were typed" do
    { 1.5 => 5_400, "2" => 7_200, 0 => 0, -3 => 0, 1e12 => 36_000_000, nil => nil, "" => nil, "lots" => nil }.each do |hours, seconds|
      actual = Telescreen.parse(telescreen_project(result: "pass", fields: { "deflateHours" => hours })).deduction_seconds
      seconds.nil? ? assert_nil(actual, hours.inspect) : assert_equal(seconds, actual, hours.inspect)
    end
  end

  test "open projects come a page at a time" do
    answer = lambda do |_, path, _|
      query = Rack::Utils.parse_query(URI(path).query)
      next [ 200, { total: 0, projects: [] } ] if query["state"] == "pending_rejection"
      count = query["offset"] == "0" ? 100 : 20
      [ 200, { total: 120, projects: Array.new(count) { telescreen_project("p-#{query["offset"]}-#{it}") } } ]
    end
    stub_telescreen(answer) do |requests|
      assert_equal 120, Telescreen.open_projects.map(&:id).uniq.size
      assert_equal 3, requests.size
    end
  end

  test "a no is told apart from a failure" do
    { 400 => true, 404 => true, 409 => true, 401 => false, 429 => false, 500 => false }.each do |status, refused|
      stub_telescreen(->(*) { [ status, { message: "because" } ] }) do
        error = assert_raises(Telescreen::Error) { Telescreen.project("x") }
        assert_equal refused, error.is_a?(Telescreen::Refused), status
        assert_match(/because/, error.message)
      end
    end
    stub_telescreen(->(*) { [ 502, "<html>" ] }) { assert_raises(Telescreen::Error) { Telescreen.project("x") } }
    stub_telescreen(->(*) { [ 200, { project: nil } ] }) { assert_raises(Telescreen::Error) { Telescreen.project("x") } }
  end
end
