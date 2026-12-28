require "test_helper"

class ShipApprovalTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @maker = users(:fiona)
    @maker.update_columns(hackatime_uid: "42", hackatime_trust_level: "blue", hackatime_trust_checked_at: Time.current)
    @reviewer = users(:boss)
    @ship = Ship.create!(user: @maker, project: projects(:knight_rider), name: "Knight Rider", description: "d", repo_url: "https://github.com/x/y",
                         demo_url: "https://example.com", hackatime_projects: [ "knight-rider" ], hackatime_seconds: 36_000, streak_bonus_pawns: 3,
                         status: "fraud_passed", fraud_result: "pass", fraud_sent_at: 1.day.ago, telescreen_project_id: "tele-1")
  end

  test "approving pays hours and streak bonus, once, and closes it on Telescreen" do
    telescreen do |requests|
      perform_enqueued_jobs { approve }
      assert_equal [ "POST", "/projects/tele-1/outcome", { "status" => "approved" } ], requests.last
      assert_equal 13, @maker.reload.pawns
      payout = @ship.reload.payout
      assert_equal [ 13, @reviewer, "Shipped Knight Rider: 10 for its hours + 3 streak bonus" ], payout.values_at(:amount, :admin, :reason)
      assert @ship.approved?
      assert_equal 36_000, @ship.approved_seconds
      assert_nil @ship.review_note, "the note is for Unified, not the maker"

      error = assert_raises(Ship::NotReviewable) { approve }
      assert_match(/already|This one is approved/, error.message)
      assert_raises(Ship::NotReviewable) { @ship.reject!(@reviewer, note: "Changed my mind") }
      assert_equal 13, @maker.reload.pawns
    end
    assert_raises(ActiveRecord::RecordNotUnique) { PawnTransaction.apply!(user: @maker, amount: 1, reason: "again", ship: @ship) }
  end

  test "two reviewers approving at once pay it once" do
    stale = Ship.find(@ship.id)
    telescreen do
      approve
      assert_raises(Ship::NotReviewable) { stale.approve!(@reviewer, hours: 10, note: "Good bot.") }
    end
    assert_equal 1, PawnTransaction.where(ship: @ship).count
  end

  test "hours the Fraud Squad took off aren't paid, and can't be put back" do
    telescreen(result: "pass_with_deduction", fields: { "deflateHours" => 2.5 }) do
      refused(/7.5 hours at most/, hours: 10)
      approve hours: 7.5
    end
    assert_equal 27_000, @ship.reload.approved_seconds
    assert_equal 7 + 3, @maker.reload.pawns
    assert_equal 1_800, @maker.pawn_seconds_carry
  end

  test "fewer hours need a reason" do
    telescreen do
      refused(/Say why it's fewer/, hours: 4)
      approve hours: 4, time_note: "The rest was another bot."
    end
    assert_equal [ 14_400, "The rest was another bot." ], @ship.reload.values_at(:approved_seconds, :approved_time_note)
    assert_equal 7, @maker.reload.pawns
  end

  test "hours that don't fit in two decimals still pay in full" do
    @ship.update!(hackatime_seconds: 35_999)
    telescreen { approve hours: @ship.approvable_hours }
    assert_equal 35_999, @ship.reload.approved_seconds
    assert_equal [ 9, 3_599 ], [ @ship.hour_pawns, @maker.reload.pawn_seconds_carry ]
  end

  test "a deduction we weren't told the size of has to be looked up" do
    telescreen(result: "pass_with_deduction") do
      refused(/Look up how many/, hours: 10)
      approve hours: 9, time_note: "1 hour off, per the Fraud Squad."
    end
    assert_equal 9 + 3, @maker.reload.pawns
  end

  test "what can't be approved" do
    telescreen do
      refused(/own ship/, by: @maker)
      refused(/Only reviewers/, by: User.create!(hca_id: "ident!nobody"))
      refused(/Say why/, note: " ")
      [ 0, -1, "", "lots", "NaN", "Infinity" ].each { refused(/how many hours/, hours: it) }
      %w[ pending fraud_review changes_requested rejected ].each do |status|
        @ship.update_columns(status:)
        refused(/back from fraud review can be approved/, status:)
      end
    end
  end

  test "it's checked with Telescreen first: a reopened pass, or no answer, pays nothing" do
    telescreen(state: "pending_rejection") { assert_raises(Ship::NotReviewable) { approve } }
    assert @ship.reload.fraud_review?
    @ship.update!(status: "fraud_passed", fraud_checked_at: nil)
    stub_telescreen(->(*) { [ 500, {} ] }) { refused(/couldn't confirm/) }
    refused(/couldn't confirm/) # not set up at all
    assert_equal 0, @maker.reload.pawns
  end

  test "a red flag stops it" do
    @maker.update_columns(hackatime_trust_level: "red")
    telescreen { refused(/red flag/) }
  end

  test "a ship too short for a pawn is approved without one" do
    @ship.update!(hackatime_seconds: 600, streak_bonus_pawns: 0)
    telescreen { approve hours: @ship.approvable_hours }
    assert @ship.reload.approved?
    assert_nil @ship.payout
    assert_equal 600, @maker.reload.pawn_seconds_carry
  end

  test "minutes left over add up across ships, and a paid ship keeps what it paid" do
    short = { hackatime_seconds: 58 * 60, streak_bonus_pawns: 0 }
    @ship.update!(short)
    second = Ship.create!(@ship.attributes.except("id").merge("telescreen_project_id" => "tele-2", "project_id" => nil))
    telescreen { approve hours: @ship.approvable_hours }
    assert_equal 0, @maker.reload.pawns
    assert_equal 1, second.reload.pawns, "what approving it would pay"

    stub_telescreen(->(*) { [ 200, { project: telescreen_project("tele-2", result: "pass") } ] }) do
      second.approve!(@reviewer, hours: second.approvable_hours, note: "Good.")
    end
    assert_equal 1, @maker.reload.pawns
    assert_equal 56 * 60, @maker.pawn_seconds_carry
    assert_equal [ 0, 1 ], [ @ship.reload.pawns, second.reload.pawns ]
  end

  test "approving pays the lock-in it was shipped for, apart from the ship's own pawns" do
    @ship.project.update_columns(hackatime_projects: [ "knight-rider" ])
    monday = Standings.current_week_start - 14
    lock_in = LockIn.new(user: @maker, project: @ship.project, target_hours: 20, bonus_pawns: 8, week_start: monday, locked_on: monday,
                         created_at: monday.in_time_zone("UTC"), seconds: 20 * 3600)
    lock_in.save!(validate: false)
    @ship.update!(created_at: monday.in_time_zone("UTC") + 2.days)

    telescreen { assert_enqueued_with(job: NotifyShipApprovedJob, args: [ @ship.id, 8 ]) { approve } }
    assert_equal 13 + 8, @maker.reload.pawns
    assert_equal 13, @ship.reload.payout.amount
    assert lock_in.reload.met?
  end

  test "nothing from someone banned can be approved or sent to fraud review" do
    @maker.ban!(@reviewer, reason: "Faked hours")
    telescreen do
      refused(/banned/)
      @ship.update!(status: "pending")
      assert_match(/banned/, assert_raises(Ship::NotReviewable) { @ship.send_to_fraud_review!(@reviewer) }.message)
    end
    @ship.reject!(@reviewer, note: "Faked hours")
    assert @ship.rejected?
  end

  test "a fraud rejection after approval keeps the pawns but raises a red flag" do
    telescreen { approve }
    rejected = Telescreen.parse(telescreen_project(state: "decided", result: "fraud", outcome: "rejected"))
    2.times { @ship.apply_fraud_review!(rejected, as_of: Time.current) }
    assert @ship.reload.approved?
    assert @ship.held?
    assert_not Unified.submittable?(@ship)
    assert_equal 13, @maker.reload.pawns
    assert_equal 1, @ship.reviews.where(action: "fraud_rejected").count

    @ship.apply_fraud_review!(Telescreen.parse(telescreen_project(state: "decided", result: "pass", outcome: "approved")), as_of: Time.current)
    assert_not @ship.held?
  end

  test "the economy counts the hours that were approved" do
    before = Economy.report.hours
    telescreen { approve hours: 4, time_note: "Another bot." }
    assert_in_delta before - 6, Economy.report.hours
  end

  private

  def telescreen(result: "pass", state: "awaiting_review", **rest, &)
    result = nil if state == "pending_rejection"
    stub_telescreen(->(*) { [ 200, { project: telescreen_project(state:, result:, **rest) } ] }, &)
  end

  def approve(hours: 10, note: "Alpha-beta search.", by: @reviewer, **rest) = @ship.reload.approve!(by, hours:, note:, **rest)

  def refused(message, status: "fraud_passed", **options)
    error = assert_raises(Ship::NotReviewable) { approve(**options) }
    assert_match message, error.message
    assert_equal status, @ship.reload.status
    assert_nil @ship.payout
  end
end
