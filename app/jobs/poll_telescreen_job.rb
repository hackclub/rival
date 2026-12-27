# Keeps ships in step with Telescreen. It's how we hear about a pass (which
# waits for our own decision, so there's no webhook for it), a pass that's been
# reopened, and anything a webhook missed. Two requests in the usual case, however
# many ships are waiting.
class PollTelescreenJob < ApplicationJob
  queue_as :default

  limits_concurrency to: 1, key: ->(*) { "poll_telescreen" }, duration: 10.minutes, on_conflict: :discard

  RESEND_AFTER = 10.minutes

  def perform
    return unless Telescreen.configured?

    resend_lost
    as_of = Time.current
    open = Telescreen.open_projects.index_by(&:id)

    # Rejected ships too: an open project may be a rejection they took back.
    Ship.rejected.where(telescreen_project_id: open.keys).or(Ship.with_fraud_squad).includes(:user).find_each do |ship|
      if (project = open[ship.telescreen_project_id])
        ship.apply_fraud_review!(project, as_of:)
      else # decided or withdrawn
        SyncTelescreenProjectJob.perform_later(ship.telescreen_project_id)
      end
    end
  rescue Telescreen::Error => error
    Rails.logger.warn("[telescreen] poll failed, trying again next time: #{error.message}")
  end

  private

  # Ships whose submission never got through.
  def resend_lost
    Ship.where(status: "fraud_review", telescreen_project_id: nil, fraud_sent_at: ...RESEND_AFTER.ago)
        .ids.each { SubmitToTelescreenJob.perform_later(it) }
  end
end
