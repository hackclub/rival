# One person's Hackatime days (see SyncActivityJob). At most one per person at
# a time: if an earlier one is still queued or running, this one is dropped.
# Not forced, so someone synced in the last few minutes (by opening their
# streak or the standings) isn't asked about again.
class SyncUserActivityJob < ApplicationJob
  queue_as :default
  limits_concurrency to: 1, key: ->(user_id) { user_id }, duration: 1.hour, on_conflict: :discard

  def perform(user_id)
    user = User.find_by(id: user_id) or return
    ActivitySync.call(user)
  end
end
