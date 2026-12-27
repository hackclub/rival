# Puts a ship in the Fraud Squad's queue. Safe to run twice: Telescreen gives
# back the same project. If it still can't be reached after a few tries,
# PollTelescreenJob starts it again.
class SubmitToTelescreenJob < ApplicationJob
  queue_as :default

  retry_on Telescreen::Error, wait: :polynomially_longer, attempts: 5 do |job, error|
    Rails.logger.warn("[telescreen] giving up on sending ship #{job.arguments.first} for now: #{error.message}")
  end

  def perform(ship_id)
    ship = Ship.find_by(id: ship_id)
    return unless ship&.fraud_review? && ship.telescreen_project_id.nil? && Telescreen.configured?

    project_id = Telescreen.submit(ship)
    Ship.where(id: ship.id, status: "fraud_review", telescreen_project_id: nil)
        .update_all(telescreen_project_id: project_id, updated_at: Time.current)
  rescue Telescreen::Refused => error
    Rails.logger.warn("[telescreen] ship #{ship_id} refused: #{error.message}")
    ship.fraud_submission_refused!(error.message)
  end
end
