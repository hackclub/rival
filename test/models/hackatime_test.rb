require "test_helper"

class HackatimeTest < ActiveSupport::TestCase
  test "projects are the ones with no time before the start date" do
    user = users(:fiona)
    link_hackatime!(user)
    answers = {
      {} => [ %w[ old 9000 ], %w[ new 3600 ], %w[ idle 0 ] ],
      { end_date: Hackatime::START_DATE.iso8601 } => [ %w[ old 1000 ] ]
    }
    asked = []
    original = Hackatime.method(:tracked_projects)
    Hackatime.define_singleton_method(:tracked_projects) do |token, **filters|
      asked << [ token, filters ]
      answers.fetch(filters).map { |name, seconds| Hackatime::TrackedProject.new(name:, seconds: seconds.to_i) }
    end

    assert_equal [ Hackatime::TrackedProject.new(name: "new", seconds: 3600) ], Hackatime.projects(user)
    assert_equal [ user.hackatime_access_token ], asked.map(&:first).uniq
  ensure
    Hackatime.define_singleton_method(:tracked_projects, original)
  end

  test "a project listed with no time before the start date still counts" do
    user = users(:fiona)
    link_hackatime!(user)
    answers = {
      {} => [ %w[ fresh 4667 ] ],
      { end_date: Hackatime::START_DATE.iso8601 } => [ %w[ fresh 0 ] ]
    }
    original = Hackatime.method(:tracked_projects)
    Hackatime.define_singleton_method(:tracked_projects) do |token, **filters|
      answers.fetch(filters).map { |name, seconds| Hackatime::TrackedProject.new(name:, seconds: seconds.to_i) }
    end

    assert_equal [ Hackatime::TrackedProject.new(name: "fresh", seconds: 4667) ], Hackatime.projects(user, refresh: true)
  ensure
    Hackatime.define_singleton_method(:tracked_projects, original)
  end

  test "a revoked token unlinks the user" do
    user = users(:fiona)
    link_hackatime!(user)
    original = Hackatime.method(:tracked_projects)
    Hackatime.define_singleton_method(:tracked_projects) { |*, **| raise Hackatime::Expired }

    assert_raises(Hackatime::Expired) { Hackatime.projects(user) }
    assert_not user.reload.hackatime_linked?
  ensure
    Hackatime.define_singleton_method(:tracked_projects, original)
  end

  test "projects needs a linked user" do
    assert_raises(Hackatime::Expired) { Hackatime.projects(users(:fiona)) }
  end

  test "trust comes from their own token, and no answer is never a clean one" do
    user = users(:fiona)
    link_hackatime!(user, uid: "42")
    with_response(id: 42, trust_factor: { trust_level: "yellow" }) do |requests|
      assert_equal "yellow", Hackatime.trust_level(user)
      assert_equal "Bearer #{user.hackatime_access_token}", requests.last["Authorization"]
      assert_equal "/api/v1/authenticated/me", requests.last["path"]
    end
    user.update_columns(hackatime_trust_level: "red")
    with_response(id: 42) { assert_raises(Hackatime::Error) { user.refresh_hackatime_trust! } }
    assert_equal "red", user.reload.hackatime_trust_level
  end

  test "with an admin key, trust comes from the admin API, for that person only" do
    user = users(:fiona)
    link_hackatime!(user, uid: "42")
    ENV["HACKATIME_ADMIN_API_KEY"] = "hka_test"
    with_response(users: [ { id: 7, trust_level: "green" }, { id: 42, trust_level: "red" } ]) do |requests|
      user.refresh_hackatime_trust!
      assert_equal "red", user.hackatime_trust_level
      assert user.hackatime_trust_checked_at
      assert_equal "Bearer hka_test", requests.last["Authorization"]
      assert_equal "/api/admin/v1/user/info_batch?ids=42", requests.last["path"]
    end
    with_response(users: [ { id: 7, trust_level: "green" } ]) { assert_raises(Hackatime::Error) { Hackatime.trust_level(user) } }
  ensure
    ENV.delete("HACKATIME_ADMIN_API_KEY")
  end

  test "someone who revokes us keeps their last trust level" do
    user = users(:fiona)
    link_hackatime!(user)
    user.update_columns(hackatime_trust_level: "red")
    user.unlink_hackatime!
    assert_equal "red", user.reload.hackatime_trust_level
    assert_not user.rankable?
    assert_raises(Hackatime::Expired) { Hackatime.trust_level(user) }
  end

  private

  # Answers every request with `body` as JSON; yields the requests made.
  def with_response(**body)
    requests = []
    response = Net::HTTPOK.new("1.1", "200", "OK")
    response.define_singleton_method(:body) { body.to_json }
    client = Object.new
    client.define_singleton_method(:get) { |path, headers| requests << headers.merge("path" => path); response }
    original = Hackatime.method(:http)
    Hackatime.define_singleton_method(:http) { |_uri, &block| block.call(client) }
    yield requests
  ensure
    Hackatime.define_singleton_method(:http, original)
  end
end
