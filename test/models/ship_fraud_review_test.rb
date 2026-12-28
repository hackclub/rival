require "test_helper"

class ShipFraudReviewTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @maker = users(:fiona)
    @maker.update_columns(hackatime_uid: "42", hackatime_trust_level: "blue", hackatime_trust_checked_at: Time.current)
    @project = projects(:knight_rider)
    @reviewer = users(:boss)
    @ship = Ship.create!(user: @maker, project: @project, name: "Knight Rider", description: "d", repo_url: "https://github.com/x/y",
                         demo_url: "https://example.com", hackatime_projects: [ "knight-rider" ], hackatime_seconds: 36_000, streak_bonus_pawns: 3)
  end

  test "a reviewer sends it, and it's still in review as far as its maker knows" do
    stub_telescreen(->(*) { [ 201, { id: "tele-1" } ] }) do |requests|
      perform_enqueued_jobs { @ship.send_to_fraud_review!(@reviewer) }
      @ship.reload
      assert @ship.fraud_review?
      assert_equal "tele-1", @ship.telescreen_project_id
      assert_equal @reviewer, @ship.reviews.last.reviewer
      assert @project.reload.in_review?
      assert_equal 3, @maker.ships.in_review.sum(:streak_bonus_pawns)

      error = assert_raises(Ship::NotReviewable) { @ship.send_to_fraud_review!(@reviewer) }
      assert_match(/already in fraud review/, error.message)
      assert_raises(Ship::NotReviewable) { @ship.reject!(@reviewer, note: "no") }
      assert_raises(Ship::NotReviewable) { @ship.request_changes!(@reviewer, note: "no") }
      SubmitToTelescreenJob.perform_now(@ship.id)
      assert_equal 1, requests.size
    end
  end

  test "who and what can't be sent" do
    refused = ->(message, by: @reviewer) do
      error = assert_raises(Ship::NotReviewable) { @ship.reload.send_to_fraud_review!(by) }
      assert_match message, error.message
      assert @ship.reload.pending?
    end

    refused.(/isn't set up/)
    stub_telescreen do |requests|
      refused.(/Only reviewers/, by: User.create!(hca_id: "ident!nobody"))
      refused.(/own ship/, by: @maker)

      @maker.update_columns(hackatime_trust_level: "red")
      refused.(/red flag/)
      @maker.update_columns(hackatime_trust_level: "blue", hackatime_uid: nil, slack_id: nil)
      refused.(/linked/)
      @maker.update_columns(hackatime_uid: "42")
      @ship.update!(hackatime_projects: [])
      refused.(/no Hackatime projects/)
      assert_empty requests
      assert_enqueued_jobs 0
    end
  end

  test "trust is asked again first, so a new red flag stops it" do
    @maker.update_columns(hackatime_trust_checked_at: 3.days.ago)
    original = Hackatime.method(:trust_level)
    Hackatime.define_singleton_method(:trust_level) { |_| "red" }
    stub_telescreen { assert_raises(Ship::NotReviewable) { @ship.send_to_fraud_review!(@reviewer) } }
    assert @ship.reload.pending?
    Hackatime.define_singleton_method(:trust_level) { |_| raise Hackatime::Error, "down" }
    @maker.update_columns(hackatime_trust_level: "blue", hackatime_trust_checked_at: 3.days.ago)
    stub_telescreen { @ship.reload.send_to_fraud_review!(@reviewer) }
    assert @ship.reload.fraud_review?, "no answer leaves the last one standing"
  ensure
    Hackatime.define_singleton_method(:trust_level, original)
  end

  test "if Telescreen won't take it, it's back with reviewers and says why" do
    stub_telescreen(->(*) { [ 400, { message: "codeUrl must be a valid URL" } ] }) do
      perform_enqueued_jobs { @ship.send_to_fraud_review!(@reviewer) }
    end
    assert @ship.reload.pending?
    assert_equal "fraud_refused", @ship.reviews.last.action
    assert_match(/codeUrl must be a valid URL/, @ship.reviews.last.note)
  end

  test "if Telescreen's down, it waits and the poll sends it again" do
    stub_telescreen(->(*) { [ 500, {} ] }) do
      @ship.send_to_fraud_review!(@reviewer)
      SubmitToTelescreenJob.perform_now(@ship.id)
    end
    assert @ship.reload.fraud_review?
    clear_enqueued_jobs

    lists = ->(*) { [ 200, { total: 0, projects: [] } ] }
    stub_telescreen(lists) { PollTelescreenJob.perform_now }
    assert_no_enqueued_jobs only: SubmitToTelescreenJob
    travel(11.minutes) { stub_telescreen(lists) { PollTelescreenJob.perform_now } }
    assert_enqueued_with(job: SubmitToTelescreenJob, args: [ @ship.id ])
  end

  test "a pass comes back to reviewers, with the hours taken off" do
    sent!
    apply result: "pass_with_deduction", fields: { "deflateHours" => 1.5 }
    assert @ship.fraud_passed?
    assert_equal 5_400, @ship.fraud_deduction_seconds
    assert_equal Time.utc(2026, 12, 27, 10), @ship.fraud_decided_at
    assert_nil @ship.fraud_note
    assert_nil @ship.review_note
    assert @project.reload.in_review?

    assert_no_difference(-> { @ship.reviews.count }) { apply result: "pass_with_deduction", fields: { "deflateHours" => 1.5 } }
    apply result: "pass_with_deduction", fields: { "deflateHours" => 99 }
    assert_equal 36_000, @ship.fraud_deduction_seconds, "never more than there was"
    apply result: "pass_with_deduction"
    assert @ship.fraud_deduction_missing?
    apply result: "could_not_review"
    assert @ship.fraud_passed?
    assert_equal "could_not_review", @ship.fraud_result
  end

  test "a fraud rejection tells the maker nothing, and can be taken back" do
    sent!
    apply state: "decided", result: "fraud", outcome: "rejected"
    assert @ship.rejected? && @ship.fraud_rejected?
    assert_equal Ship::FRAUD_REJECTED_NOTE, @ship.review_note
    assert_not_includes @ship.attributes.to_s + @ship.reviews.map(&:note).to_s, "secret intel"

    apply state: "awaiting_review"
    assert @ship.fraud_review?
    assert_nil @ship.review_note
    assert_nil @ship.fraud_result
    apply result: "pass"
    assert @ship.fraud_passed?
    assert_equal %w[ fraud_rejected fraud_reopened fraud_reviewed ], @ship.reviews.pluck(:action)
  end

  test "a pass that turns into a case goes back to waiting" do
    sent!
    apply result: "pass"
    apply state: "pending_rejection"
    assert @ship.fraud_review?
  end

  test "an answer read before the one we have is ignored, and so is another project's" do
    sent!
    apply state: "decided", result: "fraud", outcome: "rejected"
    apply({ state: "awaiting_review", result: "pass" }, as_of: 1.minute.ago)
    assert @ship.rejected?
    @ship.apply_fraud_review!(Telescreen.parse(telescreen_project("tele-2", result: "pass")), as_of: Time.current)
    assert @ship.reload.rejected?
  end

  test "our own decision after a pass closes it there, and nothing there undoes it" do
    sent!
    apply result: "pass"
    stub_telescreen do |requests|
      perform_enqueued_jobs { @ship.reject!(@reviewer, note: "The demo doesn't work.") }
      assert_equal [ "POST", "/projects/tele-1/outcome", { "status" => "rejected", "reason" => "Rejected: The demo doesn't work." } ], requests.sole
    end
    apply state: "awaiting_review"
    apply result: "pass"
    apply state: "decided", result: "pass", outcome: "rejected"
    assert @ship.rejected?
    assert_equal "The demo doesn't work.", @ship.review_note
    assert_not @ship.fraud_rejected?
  end

  test "sending it back after a pass records nothing on Telescreen" do
    sent!
    apply result: "pass"
    assert_no_enqueued_jobs only: RecordTelescreenOutcomeJob do
      @ship.request_changes!(@reviewer, note: "Fix the demo.")
    end
    assert @ship.changes_requested?
  end

  test "a ship decided before fraud review isn't on Telescreen to close" do
    @ship.reject!(@reviewer, note: "No.")
    assert_no_enqueued_jobs only: RecordTelescreenOutcomeJob
  end

  test "a withdrawn one can be sent again" do
    sent!
    apply state: "withdrawn"
    assert @ship.pending?
    assert_nil @ship.telescreen_project_id
    stub_telescreen(->(*) { [ 201, { id: "tele-2" } ] }) do |requests|
      perform_enqueued_jobs { @ship.send_to_fraud_review!(@reviewer) }
      assert_equal "rival-dev-ship-#{@ship.id}-2", requests.sole.last["externalId"]
    end
    assert_equal "tele-2", @ship.reload.telescreen_project_id
  end

  test "the poll applies what's open and asks about what isn't" do
    sent!
    decided = Ship.create!(@ship.attributes.except("id").merge("telescreen_project_id" => "tele-2", "project_id" => nil))
    answer = lambda do |_, path, _|
      case path
      when /state=awaiting_review/ then [ 200, { total: 1, projects: [ telescreen_project(result: "pass") ] } ]
      when /state=pending/ then [ 200, { total: 0, projects: [] } ]
      when "/projects/tele-2" then [ 200, { project: telescreen_project("tele-2", state: "decided", result: "fraud", outcome: "rejected") } ]
      end
    end
    stub_telescreen(answer) do |requests|
      perform_enqueued_jobs { PollTelescreenJob.perform_later }
      assert_equal 3, requests.size
    end
    assert @ship.reload.fraud_passed?
    assert decided.reload.rejected?

    # They take the rejection back.
    reopened = ->(_, path, _) { [ 200, path.include?("awaiting") ? { total: 1, projects: [ telescreen_project("tele-2") ] } : { total: 0, projects: [] } ] }
    stub_telescreen(reopened) { PollTelescreenJob.perform_now }
    assert decided.reload.fraud_review?
  end

  test "a red flag found once it's back still holds it" do
    sent!
    apply result: "pass"
    @maker.update_columns(hackatime_trust_level: "red")
    @ship.reload.sync_flags!
    assert @ship.held?
    @ship.dismiss_flag!(@ship.flags.sole, @reviewer, reason: "Looked into it.")
    assert_not @ship.held?
  end

  private

  def sent!
    @ship.update!(status: "fraud_review", fraud_sent_at: Time.current, telescreen_project_id: "tele-1")
  end

  def apply(attributes = nil, as_of: Time.current, **rest)
    @ship.apply_fraud_review!(Telescreen.parse(telescreen_project(**(attributes || rest))), as_of:)
    @ship.reload
  end
end
