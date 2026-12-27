# Tells Telescreen what we decided about a project the Fraud Squad was done
# with, so it isn't left waiting there. Nothing on our side depends on it.
class RecordTelescreenOutcomeJob < ApplicationJob
  queue_as :default

  retry_on Telescreen::Error, wait: :polynomially_longer, attempts: 5 do |job, error|
    Rails.logger.warn("[telescreen] couldn't record the outcome of project #{job.arguments.first}: #{error.message}")
  end

  def perform(project_id, status, reason = nil)
    Telescreen.record_outcome(project_id, status, reason:) if project_id && Telescreen.configured?
  rescue Telescreen::Refused => error # already decided there, most likely
    Rails.logger.info("[telescreen] outcome of project #{project_id} not recorded: #{error.message}")
  end
end
