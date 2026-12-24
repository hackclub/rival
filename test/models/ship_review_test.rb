require "test_helper"

class ShipReviewTest < ActiveSupport::TestCase
  include HackatimeProjectsHelper

  setup do
    @maker = users(:fiona)
    @project = projects(:knight_rider)
    @project.update_columns(hackatime_projects: [ "knight-rider" ])
    @ship = ship_for(@project)
    @reviewer = users(:boss) # an admin
  end

  test "a reviewer (or admin) can review, but nobody else and never their own ship" do
    reviewer = User.create!(hca_id: "ident!rev", granted_roles: [ "reviewer" ])
    assert reviewer.can_review?
    assert @reviewer.can_review?
    assert_not @maker.can_review?

    assert @ship.reviewable_by?(reviewer)
    assert_not @ship.reviewable_by?(@maker)
    assert_not @ship.reviewable_by?(nil)

    @maker.grant_role!(:reviewer)
    assert_not @ship.reviewable_by?(@maker), "not even a reviewer reviews their own"
    error = assert_raises(Ship::NotReviewable) { @ship.reject!(@maker, note: "lol") }
    assert_match(/own ship/, error.message)
    assert @ship.reload.pending?
  end

  test "someone without the role can't review, even calling the model" do
    outsider = User.create!(hca_id: "ident!out")
    assert_raises(Ship::NotReviewable) { @ship.reject!(outsider, note: "no") }
    assert @ship.reload.pending?
    assert_empty @ship.reviews
  end

  test "a note is required, and kept short" do
    assert_raises(Ship::NotReviewable) { @ship.request_changes!(@reviewer, note: "   ") }
    assert_raises(Ship::NotReviewable) { @ship.reject!(@reviewer, note: "x" * (Ship::REVIEW_NOTE_MAX_LENGTH + 1)) }
    assert @ship.reload.pending?
  end

  test "rejecting is final: recorded, noted, and the Hackatime projects stay claimed" do
    @ship.reject!(@reviewer, note: "  Not a bot.  ")

    @ship.reload
    assert @ship.rejected?
    assert_equal "Not a bot.", @ship.review_note
    assert @ship.reviewed_at
    assert_equal [ [ "rejected", "Not a bot.", @reviewer.id ] ], @ship.reviews.pluck(:action, :note, :reviewer_id)
    assert @project.reload.shipped?, "still frozen"
    assert_equal [ "knight-rider" ], Ship.claimed_hackatime_projects(@maker, among: [ "knight-rider" ])

    error = assert_raises(Ship::NotReviewable) { @ship.request_changes!(@reviewer, note: "actually") }
    assert_match(/already rejected/, error.message)
  end

  test "requesting changes unfreezes the project, frees its Hackatime projects and its streak days" do
    day = DailyActivity.create!(user: @maker, day: Date.new(2026, 12, 10), seconds: 7_200, multiplier: 1.5,
                                fetched_at: Time.current, ship: @ship)
    @ship.update_columns(streak_bonus_pawns: 1)

    @ship.request_changes!(@reviewer, note: "Add a README.")

    assert @ship.reload.changes_requested?
    assert_equal 0, @ship.streak_bonus_pawns
    assert_nil day.reload.ship_id, "the day's bonus waits for the next ship"
    assert_not @project.reload.shipped?
    assert_empty Ship.claimed_hackatime_projects(@maker, among: [ "knight-rider" ])
    assert @project.update(description: "Now with a README.")
    assert_equal @ship, @project.latest_ship
  end

  test "a project sent back ships again as a new ship, without a second #rival shoutout" do
    @ship.request_changes!(@reviewer, note: "Add a README.")

    stub_hackatime_projects([ [ "knight-rider", 9_000 ] ]) do
      assert_no_difference -> { Shoutout.count } do
        @again = Ship.ship!(@project.reload)
      end
    end

    assert @again.pending?
    assert_equal 9_000, @again.hackatime_seconds
    assert_equal @again, @project.latest_ship
    assert @project.shipped?
    assert_raises(Ship::NotShippable) do
      stub_hackatime_projects([ [ "knight-rider", 9_000 ] ]) { Ship.ship!(@project.reload) }
    end
  end

  test "two reviewers deciding at once: only the first one counts" do
    stale = Ship.find(@ship.id)
    @ship.reject!(@reviewer, note: "No.")

    assert_raises(Ship::NotReviewable) { stale.request_changes!(@reviewer, note: "Change it.") }
    assert @ship.reload.rejected?
    assert_equal 1, @ship.reviews.count
  end

  test "ships sent back or rejected don't count toward the economy" do
    other = ship_for(projects(:boss_bot), seconds: 3_600)
    @ship.request_changes!(@reviewer, note: "Again.")
    assert_equal 1.0, Economy.report.hours

    other.reject!(User.create!(hca_id: "ident!rev2", granted_roles: [ "reviewer" ]), note: "No.")
    assert_equal 0, Economy.report.hours
  end

  test "a ship sent back doesn't count as shipped for a lock-in" do
    week = Standings.current_week_start
    lock_in = travel_to(week.in_time_zone("UTC") + 1.hour) { LockIn.lock!(user: @maker, project_id: @project.id, target_hours: 20) }
    lock_in.project.ships.update_all(created_at: week.in_time_zone("UTC") + 2.hours)
    assert lock_in.reload.shipped?

    @ship.request_changes!(@reviewer, note: "Again.")
    assert_not lock_in.reload.shipped?
  end

  test "the #rival shoutout for a ship sent back before it went out says nothing" do
    @maker.update!(slack_id: "U123") # only people on Slack are named
    @ship.reload
    Shoutout.ship!(@ship)
    shoutout = Shoutout.find_by!(kind: "ship", key: @ship.id.to_s)
    assert Shoutout::Message.for(shoutout, variant: 0)

    @ship.request_changes!(@reviewer, note: "Again.")
    assert_nil Shoutout::Message.for(shoutout, variant: 0)
  end

  private

  def ship_for(project, seconds: 5_400)
    Ship.create!(user: project.user, project:, name: project.name, description: project.description,
                 repo_url: project.repo_url, demo_url: "https://example.com", hackatime_projects: project.hackatime_projects,
                 hackatime_seconds: seconds)
  end
end
