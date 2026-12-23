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
end
