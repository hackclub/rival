require "test_helper"

class UnifiedTest < ActiveSupport::TestCase
  setup do
    ENV["UNIFIED_SUBMIT"] = "1"
    @maker = users(:fiona)
    @maker.update!(hackatime_uid: "42", birthdate: "2010-04-01", phone_number: "+15550100",
                   address: { "street_address" => "1 Main St", "locality" => "Shelburne", "region" => "VT", "postal_code" => "05482", "country" => "US" })
    @ship = Ship.create!(user: @maker, name: "Knight Rider", description: "A bot.", repo_url: "https://github.com/fiona/rider",
                         demo_url: "https://example.com", hackatime_projects: [ "rider" ], hackatime_seconds: 36_000, created_at: Time.utc(2026, 12, 20),
                         status: "approved", approved_seconds: 27_000, approved_time_note: "Idle time", reviewed_at: Time.utc(2026, 12, 28))
    @ship.reviews.create!(reviewer: users(:boss), action: "approved", note: "Alpha-beta search.")
  end

  test "an approved ship goes with its hours, the case for them, and gets ticked" do
    stub_airtable do |records|
      Unified.sync!(@ship)
      row = records.values.sole
      assert_equal "rival-dev-ship-#{@ship.id}", row["Submission Key"]
      assert row[Unified::SUBMIT]
      assert_equal [ 7.5, "fiona", "Shelburne", "2010-04-01" ],
                   row.values_at("Optional - Override Hours Spent", "GitHub Username", "City", "Birthday")
      case_for = row["Optional - Override Hours Spent Justification"]
      assert_includes case_for, "Hackatime Projects: rider 12/1/2026-12/20/2026"
      assert_includes case_for, "[SPECIFIC TECHNICAL FEATURES]\nAlpha-beta search."
      assert_includes case_for, "Deflated from 10.0 to 7.5 hours: Idle time."
      assert_no_match(/fraud|telescreen|5550100/i, row.to_s)
      assert_not row.key?("Rejected")
      assert @ship.reload.airtable_submitted_at
      assert_empty Unified.unsynced

      Unified.sync!(@ship)
      assert_equal 1, records.size, "sending it again updates the same row"
    end
  end

  test "nothing is ticked for Unified while it's switched off, and nothing is retried for it" do
    ENV["UNIFIED_SUBMIT"] = nil
    stub_airtable do |records|
      Unified.sync!(@ship)
      row = records.values.sole
      assert_not row.key?(Unified::SUBMIT)
      assert_empty Unified.unsynced, "an approved ship that's written is not sent again every hour"
      @ship.update!(status: "rejected", review_note: "A copy.")
      assert_equal [ @ship ], Unified.unsynced.to_a, "a change still is"
    end
  ensure
    ENV["UNIFIED_SUBMIT"] = "1"
  end

  test "without an address or birthday it waits, until we or Airtable have them" do
    @maker.update!(birthdate: nil, address: nil)
    stub_airtable do |records|
      Unified.sync!(@ship)
      row = records.values.sole
      assert_not row[Unified::SUBMIT]
      assert_equal [ @ship ], Unified.unsynced.to_a

      row.merge!("Address (Line 1)" => "1 Main St", "City" => "Shelburne", "ZIP / Postal Code" => "05482", "Country" => "US", "Birthday" => "2010-04-01")
      SubmitToUnifiedJob.perform_now
      assert records.values.sole[Unified::SUBMIT]
      assert_equal "1 Main St", records.values.sole["Address (Line 1)"], "ours being blank doesn't wipe it"
    end
  end

  test "ineligible makers and red flags are never ticked" do
    stub_airtable do |records|
      @maker.update!(ysws_eligible: false)
      Unified.sync!(@ship)
      assert_not records.values.sole[Unified::SUBMIT]

      @maker.update!(ysws_eligible: false, verification_status: "needs_submission")
      Unified.sync!(@ship)
      assert_not records.values.sole[Unified::SUBMIT], "not verified yet isn't eligible"

      @maker.update!(ysws_eligible: true, verification_status: "verified")
      Unified.sync!(@ship)
      assert records.values.sole[Unified::SUBMIT]
      ShipFlag.sync_late_rejection!(@ship, true)
      Unified.sync!(@ship)
      assert_not records.values.sole[Unified::SUBMIT]
    end
  end

  test "a rejected ship is marked so, with its maker's details, and never ticked" do
    @ship.update!(status: "rejected", review_note: "A copy.")
    stub_airtable do |records|
      Unified.sync!(@ship)
      row = records.values.sole
      assert_equal [ true, "A copy." ], row.values_at("Rejected", "Rejection Reason")
      assert_equal "1 Main St", row["Address (Line 1)"]
      assert_empty row.keys & (Unified::APPROVAL_FIELDS + [ Unified::SUBMIT ])
    end
  end

  test "the row's Airtable ID and the times are written back to it" do
    stub_airtable do |records|
      Unified.sync!(@ship)
      row = records.values.sole
      assert_equal row["id"] || records.keys.sole, @ship.reload.airtable_record_id
      assert_equal @ship.airtable_record_id, row[Unified::RECORD_ID]
      assert row[Unified::LAST_UPDATED].present?
      assert_nil row[Unified::FIRST_SUBMITTED], "nothing's been ticked yet, so not submitted"
    end
  end

  test "ships in review aren't sent, and nothing is without a token or in tests" do
    @ship.update!(status: "fraud_passed")
    stub_airtable do |records|
      Unified.sync!(@ship)
      SubmitToUnifiedJob.perform_now
      assert_empty records
    end
    assert_not Airtable.configured?
    assert_raises(Airtable::Error) { Airtable.update("rec", {}) }
  end

  test "an error leaves it for the sweep, and never quotes what was sent" do
    stub_airtable(error: [ 422, { error: { type: "INVALID_VALUE", message: "Bad value 1 Main St" } } ]) do
      error = assert_raises(Airtable::Error) { Unified.sync!(@ship) }
      assert_equal "HTTP 422 INVALID_VALUE", error.message
      assert_nothing_raised { SubmitToUnifiedJob.perform_now }
    end
    assert_equal [ @ship ], Unified.unsynced.to_a
  end

  test "the base id can be pasted from the address bar" do
    stub_airtable do
      assert_equal %w[ app123 tbl456 ], [ Airtable.base_id, Airtable.table ]
      ENV["AIRTABLE_BASE_ID"] = "app123"
      assert_equal [ "app123", "YSWS Project Submission" ], [ Airtable.base_id, Airtable.table ]
    end
  end
end
