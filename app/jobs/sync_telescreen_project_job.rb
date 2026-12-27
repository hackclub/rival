# Asks Telescreen about one project and applies the answer to its ship. Always
# what's true now, so it doesn't matter how often or in what order it runs.
class SyncTelescreenProjectJob < ApplicationJob
  queue_as :default

  retry_on Telescreen::Error, wait: :polynomially_longer, attempts: 5 do |job, error|
    Rails.logger.warn("[telescreen] couldn't read project #{job.arguments.first}: #{error.message}")
  end

  def perform(project_id)
    ship = Ship.find_by(telescreen_project_id: project_id)
    return unless ship && Telescreen.configured?

    as_of = Time.current
    ship.apply_fraud_review!(Telescreen.project(project_id), as_of:)
  rescue Telescreen::Refused => error
    Rails.logger.warn("[telescreen] project #{project_id}: #{error.message}")
  end
end
