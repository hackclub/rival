# Sends decided ships to Airtable for Unified (see Unified). With a ship, that
# one, right after it's decided. Without, the hourly sweep: whatever Airtable
# hasn't got, or is still waiting for an address or birthday. One at a time, as
# two at once could add a ship twice, and Airtable takes 5 requests a second.
class SubmitToUnifiedJob < ApplicationJob
  queue_as :default

  limits_concurrency to: 1, key: ->(*) { "unified" }, duration: 15.minutes
  retry_on Airtable::Error, wait: :polynomially_longer, attempts: 5 do |job, error|
    Rails.logger.warn("[unified] ship #{job.arguments.first} not sent, leaving it to the sweep: #{error.message}")
  end

  PAUSE = 0.5

  def perform(ship_id = nil)
    return unless Airtable.configured?
    return Ship.find_by(id: ship_id)&.then { Unified.sync!(it) } if ship_id

    Unified.unsynced.find_each do |ship|
      Unified.sync!(ship)
      sleep PAUSE unless Rails.env.test?
    rescue Airtable::Error => error
      Rails.logger.warn("[unified] ship #{ship.id} not sent: #{error.message}")
    end
  end
end
