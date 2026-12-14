# Hourly: asks Hackatime for everyone's recent days, one job per person, so
# one slow or failing account doesn't hold up the rest. Runs inside the app,
# so it has the app's secrets.
class SyncActivityJob < ApplicationJob
  queue_as :default

  def perform
    User.where.not(hackatime_uid: nil).in_batches(of: 500) do |users|
      users.pluck(:id).each { SyncUserActivityJob.perform_later(it) }
    end
  end
end
