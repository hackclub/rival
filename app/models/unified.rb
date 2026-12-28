# Decided ships, as Hack Club's Unified YSWS database wants them: one row per
# ship in our Airtable base, which an automation there copies to Unified once
# "Submit to Unified" is ticked. The same rows, fields and rules as
# hackclub/wrong-tool's ShipSubmission.
#
# An approved ship is ticked once its row has the address and birthday Unified
# needs, from us or filled in on Airtable by hand; until then it waits unticked
# and the hourly sweep looks again. A rejected one goes with Rejected ticked.
# The table is HQ-only, so the maker's details go there in full, as wrong-tool
# sends them. The row's Airtable ID and the times are written back to it.
module Unified
  KEY = "Submission Key".freeze
  RECORD_ID = "Automation - YSWS Record ID".freeze
  FIRST_SUBMITTED = "Automation - First Submitted At".freeze
  LAST_UPDATED = "Automation - Last Updated At".freeze
  SUBMIT = "Automation - Submit to Unified YSWS".freeze
  NEEDED = [ "Address (Line 1)", "City", "ZIP / Postal Code", "Country", "Birthday" ].freeze
  APPROVAL_FIELDS = [
    "Optional - Override Hours Spent", "Optional - Override Hours Spent Justification",
    "Justification - Specific Technical Features", "Justification - Deflation Justification"
  ].freeze

  module_function

  # Off until the Unified job is switched on (UNIFIED_SUBMIT=1): rows are
  # written to Airtable, but nothing is ticked for Unified.
  def submit_enabled? = ENV["UNIFIED_SUBMIT"] == "1"

  # Sends a decided ship, or sends it again: its row is found by its key.
  def sync!(ship)
    return unless Airtable.configured?

    started = Time.current
    ship.reload
    return unless ship.approved? || ship.rejected?

    record = Airtable.upsert(fields(ship), merge_on: KEY)
    submit = submit_enabled? && submittable?(ship) && NEEDED.all? { record["fields"][it].to_s.strip.present? }
    changes = {}
    changes[SUBMIT] = submit if submit_enabled? && record["fields"][SUBMIT].present? != submit
    changes[RECORD_ID] = record["id"] if record["fields"][RECORD_ID] != record["id"]
    Airtable.update(record["id"], changes) if changes.any?
    ship.update_columns(airtable_record_id: record["id"], airtable_synced_at: started,
                        airtable_submitted_at: (ship.airtable_submitted_at || started if submit))
  end

  # Unified only takes people Hack Club Auth says are eligible (not verified yet
  # isn't enough), and nothing with an open red flag.
  def submittable?(ship) = ship.approved? && ship.user.ysws_eligible? && !ship.user.ysws_ineligible? && !ship.held?

  # Decided ships it hasn't got, or not since they changed, and approved ones
  # still waiting to be ticked.
  def unsynced
    decided = Ship.where(status: %w[ approved rejected ])
    changed = decided.where("airtable_synced_at IS NULL OR airtable_synced_at < ships.updated_at")
    return changed unless submit_enabled?

    changed.or(decided.where(status: "approved", airtable_submitted_at: nil))
  end

  def fields(ship)
    user = ship.user
    {
      KEY => "#{Rails.env.production? ? "rival-ship" : "rival-dev-ship"}-#{ship.id}",
      "Code URL" => ship.repo_url,
      "Playable URL" => ship.demo_url,
      "Description" => "#{ship.name}\n\n#{ship.description}",
      "First Name" => user.first_name,
      "Last Name" => user.last_name,
      "Email" => user.email,
      "Slack Username" => user.slack_display_name,
      "GitHub Username" => GithubRepo.parse(ship.repo_url)&.slug&.split("/")&.first,
      "Justification - Submitter Hackatime ID" => user.hackatime_uid,
      "Justification - Hackatime Project Name(s) + Date Range(s)" => hackatime_ranges(ship),
      **screenshot(ship),
      **personal(user),
      **(ship.approved? ? approval(ship) : APPROVAL_FIELDS.index_with(nil)),
      RECORD_ID => ship.airtable_record_id,
      FIRST_SUBMITTED => ship.airtable_submitted_at,
      LAST_UPDATED => Time.current,
      "Rejected" => ship.rejected?,
      "Rejection Reason" => (ship.review_note if ship.rejected?)
    }
  end

  # Only what we have: a blank never wipes something filled in on Airtable.
  def personal(user)
    address = user.address || {}
    { "Address (Line 1)" => address["street_address"], "City" => address["locality"], "State / Province" => address["region"],
      "ZIP / Postal Code" => address["postal_code"], "Country" => address["country"], "Birthday" => user.birthdate }.compact_blank
  end

  # The hours, always as the override, and why. Unified reads the override's
  # justification, so it has the whole case, in the layout every YSWS sends.
  def approval(ship)
    review = ship.reviews.where(action: "approved").last
    granted, shipped = hours(ship.approved_seconds), hours(ship.hackatime_seconds)
    deflation = "Deflated from #{shipped} to #{granted} hours#{": #{ship.approved_time_note}" if ship.approved_time_note}." if ship.approved_seconds < ship.hackatime_seconds

    justification = {
      "HACKATIME" => "Hackatime ID: #{ship.user.hackatime_uid || "not linked any more"}\nHackatime Projects: #{hackatime_ranges(ship)}",
      "SPECIFIC TECHNICAL FEATURES" => review&.note,
      "DEFLATION JUSTIFICATION" => deflation,
      "ADDITIONAL JUSTIFICATION" => <<~TEXT.strip
        Reviewed on Rival by #{review&.reviewer&.display_name || "a reviewer"} on #{us(ship.reviewed_at)}.
        Shipped on #{us(ship.created_at)} with #{shipped} hours, approved for #{granted}.
        Code: #{ship.repo_url}
        Demo: #{ship.demo_url}
      TEXT
    }.compact_blank.map { |title, text| "[#{title}]\n#{text}" }.join("\n\n")

    APPROVAL_FIELDS.zip([ granted, justification, review&.note, deflation ]).to_h
  end

  # Its cover, which Airtable fetches from us, so only where it can reach us.
  def screenshot(ship)
    cover = ship.project&.cover_image
    return {} unless Rails.env.production? && cover&.attached?

    url = Rails.application.routes.url_helpers.rails_storage_proxy_url(cover, host: URI(Program::URL).host, protocol: "https")
    { "Screenshot" => [ { url:, filename: cover.filename.to_s } ] }
  end

  def hackatime_ranges(ship)
    ship.hackatime_projects.map { "#{it} #{us(Hackatime::START_DATE)}-#{us(ship.created_at)}" }.join(", ")
  end

  def hours(seconds) = (seconds / 3600.0).round(2)
  def us(date) = date.to_date.strftime("%-m/%-d/%Y")
end
