require "test_helper"

class LockInTest < ActiveSupport::TestCase
  setup do
    @fiona = users(:fiona)
    @bot = projects(:knight_rider)
    @bot.update_columns(hackatime_projects: [ "bot" ])
  end

  def activity(day, seconds) =
    DailyActivity.create!(user: @fiona, day:, hackatime_seconds: { "bot" => seconds, "other" => 99_999 }, fetched_at: Time.current)

  def ship!(**attributes) = Ship.create!(user: @fiona, project: @bot, name: "Bot", description: "B", repo_url: "https://github.com/a/b",
                                         demo_url: "https://x.com", hackatime_seconds: 21 * 3600, **attributes)

  # Fiona locked in for 20 hours on Monday, did 21 and shipped it that day.
  def locked_in_and_shipped(hours: 21, **ship)
    @week = Standings.current_week_start
    travel_to @week.in_time_zone("UTC") + 1.hour do
      @lock_in = LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20)
      activity(@week, hours * 3600)
      @ship = ship!(**ship)
    end
  end

  def after_the_week(days: 1, &) = travel_to(@week.in_time_zone("UTC") + 7.days + days.days + 1.hour, &)
  def approve!(ship = @ship, seconds: ship.hackatime_seconds)
    ship.update!(status: "approved", approved_seconds: seconds)
    Ship.transaction { LockIn.pay_for!(ship) }
  end

  test "locks in a tier on a tracked project of theirs, once a week" do
    lock_in = LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 30)
    assert_equal 15, lock_in.bonus_pawns
    assert_equal Standings.current_week_start, lock_in.week_start

    assert_raises(ActiveRecord::RecordInvalid) { LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20) }
  end

  test "refuses other tiers, someone else's project, or one with no Hackatime projects" do
    assert_raises(ActiveRecord::RecordInvalid) { LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 5) }
    assert_raises(ActiveRecord::RecordInvalid) { LockIn.lock!(user: @fiona, project_id: projects(:boss_bot).id, target_hours: 20) }
    @bot.update_columns(hackatime_projects: [])
    assert_raises(ActiveRecord::RecordInvalid) { LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20) }
  end

  test "counts the project's hours from the day they locked in" do
    week = Standings.current_week_start
    travel_to week.in_time_zone("UTC") + 2.days + 12.hours do
      activity(week, 10 * 3600) # before locking in
      lock_in = LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20)
      activity(week + 2, 3 * 3600)
      assert_equal 3 * 3600, lock_in.counted_seconds
    end
  end

  test "one made under the old rules pays once when its week settles, without waiting for the review" do
    week = Standings.current_week_start
    met = missed = nil
    travel_to week.in_time_zone("UTC") + 1.hour do
      met = LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20)
      missed = LockIn.lock!(user: users(:boss), project_id: projects(:boss_bot).tap { it.update_columns(hackatime_projects: [ "x" ]) }.id, target_hours: 20)
      LockIn.update_all(pays_on_approval: false)
      activity(week + 1, 21 * 3600)
      ship!
      assert_raises(ArgumentError) { met.reload.settle! }
      LockIn.pay_for!(@bot.ships.sole)
      assert_not met.reload.settled?
    end

    travel_to week.in_time_zone("UTC") + 8.days + 1.hour do
      assert_difference -> { @fiona.reload.pawns }, 8 do
        LockIn.settle_due!
        LockIn.settle_due!
      end
      assert met.reload.met?
      assert_equal 21 * 3600, met.seconds
      assert_equal 0, missed.reload.paid_pawns
    end
  end

  test "hours without a ship don't pay" do
    week = Standings.current_week_start
    lock_in = travel_to(week.in_time_zone("UTC") + 1.hour) { LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20) }
    activity(week + 1, 25 * 3600)
    travel_to(week.in_time_zone("UTC") + 8.days + 1.hour) { lock_in.settle! }
    assert_equal 0, lock_in.reload.paid_pawns
  end

  test "not settled until the week has been over a day" do
    lock_in = LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20)
    travel_to(lock_in.ends_at + 1.hour) { LockIn.settle_due! }
    assert_nil lock_in.reload.settled_at
    travel_to(lock_in.ends_at + Standings::AWARD_AFTER) { LockIn.settle_due! }
    assert lock_in.reload.settled?
  end

  test "waits for the review, however long it takes, then pays once" do
    locked_in_and_shipped
    after_the_week do
      assert_no_difference(-> { PawnTransaction.count }) { 2.times { LockIn.settle_due! } }
      assert_not @lock_in.reload.settled?
      assert_equal 21 * 3600, @lock_in.seconds, "the hours are final"
      assert_equal [ @lock_in ], LockIn.awaiting_review_for(@fiona)
    end
    after_the_week(days: 40) do
      assert_difference(-> { @fiona.reload.pawns }, 8) { 2.times { approve! } }
      assert_no_difference(-> { @fiona.reload.pawns }) { LockIn.settle_due! }
      assert @lock_in.reload.met?
      assert_empty LockIn.awaiting_review_for(@fiona)
    end
  end

  test "approved before the week is over, it pays at once if the hours are in, or when the week settles" do
    locked_in_and_shipped hours: 5
    travel_to @week.in_time_zone("UTC") + 1.day do
      approve!
      assert_not @lock_in.reload.settled?
    end
    activity(@week + 2, 16 * 3600)
    after_the_week { assert_difference(-> { @fiona.reload.pawns }, 8) { LockIn.settle_due! } }

    LockIn.delete_all
    Ship.delete_all
    DailyActivity.delete_all
    locked_in_and_shipped
    travel_to(@week.in_time_zone("UTC") + 1.day) { assert_difference(-> { @fiona.reload.pawns }, 8) { approve! } }
  end

  test "rejected by a reviewer is missed, but a fraud rejection waits in case it's taken back" do
    locked_in_and_shipped status: "rejected"
    @ship.reviews.create!(action: "fraud_rejected")
    after_the_week do
      LockIn.settle_due!
      assert_not @lock_in.reload.settled?
      assert_empty LockIn.awaiting_review_for(@fiona), "it isn't promised to them meanwhile"
      @ship.reviews.create!(action: "rejected", reviewer: users(:boss))
      LockIn.settle_due!
      assert_equal 0, @lock_in.reload.paid_pawns
    end
  end

  test "sent back after shipping in time, it pays when the next ship is approved" do
    locked_in_and_shipped status: "changes_requested"
    after_the_week do
      LockIn.settle_due!
      @bot.update_columns(hackatime_projects: [ "something else" ])
      assert_not @lock_in.reload.settled?
      again = ship!
      assert_difference(-> { @fiona.reload.pawns }, 8) { approve!(again) }
    end
  end

  test "shipping after the deadline, or missing the hours, is missed whatever the review says" do
    locked_in_and_shipped hours: 19
    after_the_week { approve!; LockIn.settle_due! }
    assert_equal 0, @lock_in.reload.paid_pawns

    LockIn.delete_all
    Ship.delete_all
    DailyActivity.delete_all
    locked_in_and_shipped
    @ship.update!(created_at: @lock_in.ends_at + 1.minute)
    after_the_week { approve!; LockIn.settle_due! }
    assert_equal 0, @lock_in.reload.paid_pawns
    assert_equal 0, @fiona.reload.pawns
  end

  test "hours taken off in review only cost it the bonus if the target no longer holds" do
    locked_in_and_shipped
    after_the_week { approve!(seconds: 3 * 3600); LockIn.settle_due! }
    assert_equal 0, @lock_in.reload.paid_pawns

    # An hour off 21 still leaves 20.
    LockIn.update_all(settled_at: nil, paid_pawns: nil)
    after_the_week { assert_difference(-> { @fiona.reload.pawns }, 8) { approve!(seconds: 20 * 3600) } }

    # Shipped with 5, and did the rest after: nothing was taken off.
    LockIn.update_all(settled_at: nil, paid_pawns: nil)
    @ship.update!(hackatime_seconds: 5 * 3600)
    after_the_week { assert_difference(-> { @fiona.reload.pawns }, 8) { approve! } }
  end

  test "someone banned isn't paid until they're let back" do
    locked_in_and_shipped
    approve!(@ship.tap { @fiona.update!(banned_at: Time.current) })
    after_the_week { LockIn.settle_due! }
    assert_not @lock_in.reload.settled?
    @fiona.unban!
    after_the_week { assert_difference(-> { @fiona.reload.pawns }, 8) { LockIn.settle_due! } }
  end

  test "a shipped project can't be locked in on, but one sent back can" do
    ship = ship!
    error = assert_raises(ActiveRecord::RecordInvalid) { LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20) }
    assert_match "already shipped", error.message
    ship.update!(status: "changes_requested")
    assert LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20)
  end

  test "deleting the project settles it as missed" do
    locked_in_and_shipped status: "changes_requested"
    @bot.destroy!
    after_the_week { LockIn.settle_due! }
    assert_equal 0, @lock_in.reload.paid_pawns
  end
end
