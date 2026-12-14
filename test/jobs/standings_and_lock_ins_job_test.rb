require "test_helper"

class StandingsAndLockInsJobTest < ActiveJob::TestCase
  test "the payout jobs do nothing until something's due, and can run any time" do
    assert_no_difference -> { StandingsAward.count + PawnTransaction.count } do
      AwardStandingsJob.perform_now
      SettleLockInsJob.perform_now
    end
  end

  test "lock-ins are judged on freshly synced hours, and paid once" do
    projects(:knight_rider).update_columns(hackatime_projects: [ "bot" ])
    lock_in = LockIn.lock!(user: users(:fiona), project_id: projects(:knight_rider).id, target_hours: 20)
    synced = []
    original = ActivitySync.method(:call)
    ActivitySync.define_singleton_method(:call) { |user, **options| synced << [ user.id, options ] }

    travel_to(lock_in.ends_at + Standings::AWARD_AFTER + 1.minute) do
      2.times { SettleLockInsJob.perform_now }
    end

    assert_equal [ [ users(:fiona).id, { force: true } ] ], synced, "synced before settling, and settled once"
    assert lock_in.reload.settled?
  ensure
    ActivitySync.define_singleton_method(:call, original)
  end
end
