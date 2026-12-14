require "test_helper"

class SyncActivityJobTest < ActiveJob::TestCase
  setup do
    users(:fiona).update!(hackatime_uid: "1", hackatime_access_token: "token")
  end

  test "queues one sync per person linked to Hackatime, and nobody else" do
    assert_enqueued_jobs 1, only: SyncUserActivityJob do
      SyncActivityJob.perform_now
    end
  end

  test "a person who's gone is skipped rather than retried" do
    assert_nothing_raised { SyncUserActivityJob.perform_now(-1) }
  end
end
