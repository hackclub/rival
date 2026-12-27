# A project as it was when it was shipped: what it said, where it lives and the
# Hackatime time behind it, kept even if the project changes or is deleted.
class Ship < ApplicationRecord
  # pending: waiting for a reviewer. fraud_review: with the Fraud Squad
  # (Telescreen). fraud_passed: back from them, for a reviewer's last word.
  # changes_requested: sent back; the project can be changed and shipped again,
  # as a new ship. rejected: final. Makers only see "In review" for the first three.
  STATUSES = %w[ pending fraud_review fraud_passed changes_requested rejected ].freeze
  IN_REVIEW = %w[ pending fraud_review fraud_passed ].freeze
  # When a reviewer can decide it; in between it's up to the Fraud Squad.
  REVIEWABLE = %w[ pending fraud_passed ].freeze
  STATUS_LABELS = { "fraud_review" => "In fraud review", "fraud_passed" => "Back from fraud review" }.freeze
  # Telescreen's result => what it means, for reviewers.
  FRAUD_RESULTS = {
    "pass" => "Passed",
    "pass_with_deduction" => "Passed, with hours taken off",
    "could_not_review" => "They couldn't check it, so it's your call",
    "fraud" => "Rejected as fraud"
  }.freeze
  # All a maker hears when it's turned down on Telescreen, whatever the reason.
  FRAUD_REJECTED_NOTE = "This ship didn't pass our review checks. If you think that's a mistake, ask in #rival."
  REVIEW_NOTE_MAX_LENGTH = 1_000

  # Why a ready project still couldn't ship; the message is for the person.
  class NotShippable < StandardError; end
  # A review that can't happen: already decided, or their own ship.
  class NotReviewable < StandardError; end

  # Hack Club Auth says they're not eligible for YSWS programs (User#ysws_ineligible?).
  INELIGIBLE = "You're not eligible for this program. If you think that's a mistake, ask in #rival."
  INELIGIBLE_TODO = "you're not eligible, ask in #rival if you think that's a mistake"

  belongs_to :user
  belongs_to :project, optional: true
  has_many :daily_activities, dependent: :nullify # the days whose streak bonus it carries
  has_many :reviews, -> { order(:created_at, :id) }, class_name: "ShipReview", dependent: :delete_all
  has_many :flags, class_name: "ShipFlag", dependent: :delete_all

  scope :pending, -> { where(status: "pending") }
  scope :in_review, -> { where(status: IN_REVIEW) }
  scope :reviewable, -> { where(status: REVIEWABLE) }
  scope :rejected, -> { where(status: "rejected") }
  # On Telescreen, and not decided by us yet.
  scope :with_fraud_squad, -> { where(status: %w[ fraud_review fraud_passed ]).where.not(telescreen_project_id: nil) }
  # Ships that still stand: they freeze their project and keep its Hackatime
  # projects claimed. One sent back for changes doesn't: it's shipped again.
  scope :standing, -> { where.not(status: "changes_requested") }
  # Ships whose hours count toward what's shipped (stats, the economy).
  scope :counted, -> { where.not(status: %w[ changes_requested rejected ]) }

  STATUSES.each do |status|
    define_method(:"#{status}?") { self.status == status }
  end

  validates :name, :description, :repo_url, :demo_url, presence: true
  validates :status, inclusion: { in: STATUSES }

  def in_review? = IN_REVIEW.include?(status)
  def reviewable? = REVIEWABLE.include?(status)
  def self.label_for(status) = STATUS_LABELS.fetch(status) { status.humanize }
  def status_label = self.class.label_for(status)

  def hackatime_hours = (hackatime_seconds / 3600.0).round(1)

  # Which of `among` (Hackatime project names) any of the user's ships
  # already counted, whether or not its project still exists.
  def self.claimed_hackatime_projects(user, among:)
    return [] if among.empty?

    user.ships.standing.where("hackatime_projects && ARRAY[?]::varchar[]", among).pluck(:hackatime_projects).flatten.uniq & among
  end

  # Ships a project that's ready, with its time asked of Hackatime right now.
  # A project ships once, and a Hackatime project counts for one ship ever.
  # Raises NotShippable, or Hackatime::Error if Hackatime can't say. Tells
  # #rival once it's shipped (Shoutout).
  def self.ship!(project)
    user = project.user
    raise NotShippable, INELIGIBLE if user.ysws_ineligible?

    tracked = Hackatime.projects(user, refresh: true).index_by(&:name)

    # The user's row is locked, so two of their projects can't ship the same
    # Hackatime project at once, and pressing Ship twice can't ship twice.
    ship, resubmission = user.with_lock do
      project.lock!
      raise NotShippable, "#{project.name} is already shipped." if project.ships.standing.exists?
      resubmission = project.ships.exists? # sent back for changes before

      gone = project.hackatime_projects - tracked.keys
      if gone.any?
        raise NotShippable, "#{gone.to_sentence} isn't on Hackatime as a project started since " \
                            "#{Hackatime::START_DATE.to_fs(:long)} any more. Pick its projects again."
      end

      claimed = claimed_hackatime_projects(user, among: project.hackatime_projects)
      raise NotShippable, "#{claimed.to_sentence} was already shipped with another project. Pick its projects again." if claimed.any?

      ship = project.ships.create!(
        user: project.user,
        name: project.name, description: project.description,
        repo_url: project.repo_url, demo_url: project.demo_url,
        hackatime_projects: project.hackatime_projects,
        hackatime_seconds: project.hackatime_projects.sum { tracked.fetch(it).seconds })
      ship.claim_streak_bonus!
      ship.sync_flags!
      [ ship, resubmission ]
    end
    Shoutout.ship!(ship) unless resubmission # #rival heard about it the first time
    ship
  end

  # A reviewer sends it back with what to change. The project can be changed
  # and shipped again, its Hackatime projects aren't claimed any more, and the
  # days whose streak bonus it carried go back to waiting for a ship.
  def request_changes!(reviewer, note:)
    review!(reviewer, "changes_requested", note:) do
      daily_activities.update_all(ship_id: nil, updated_at: Time.current)
      update!(streak_bonus_pawns: 0)
    end
  end

  # A reviewer turns it down for good. Its Hackatime projects stay claimed.
  def reject!(reviewer, note:)
    review!(reviewer, "rejected", note:)
  end

  # A reviewer is happy with it, so it goes to the Fraud Squad. We ask
  # Hackatime about the maker again first if it's been a while; if it won't
  # say, the last answer stands (the Fraud Squad looks at Hackatime itself).
  def send_to_fraud_review!(reviewer)
    check_reviewer!(reviewer)
    raise NotReviewable, "Telescreen isn't set up here, so nothing can be sent to it." unless Telescreen.configured?

    refresh_trust
    with_lock do
      raise NotReviewable, "This ship is already #{status_phrase}." unless pending?
      raise NotReviewable, "It has no Hackatime projects, so there's nothing for them to check." if hackatime_projects.empty?
      raise NotReviewable, "Its maker has no Hackatime or Slack account linked, so they can't be looked up." if user.hackatime_uid.blank? && user.slack_id.blank?

      sync_flags!
      raise NotReviewable, "It has a red flag, which an admin has to dismiss first." if held?

      reviews.create!(reviewer:, action: "sent_to_fraud")
      update!(status: "fraud_review", fraud_sent_at: Time.current, telescreen_project_id: nil, fraud_result: nil,
              fraud_deduction_seconds: nil, fraud_note: nil, fraud_decided_at: nil, fraud_checked_at: nil)
    end
    SubmitToTelescreenJob.perform_later(id)
    self
  end

  # Telescreen won't take it (a link it can't read, say), so it's back with
  # reviewers, who see why.
  def fraud_submission_refused!(message)
    with_lock do
      next unless fraud_review? && telescreen_project_id.nil?

      reviews.create!(action: "fraud_refused", note: message)
      update!(status: "pending", fraud_sent_at: nil)
    end
  end

  # Brings the ship in line with its project on Telescreen, as it was at
  # `as_of`. Handles changes of mind both ways: the Fraud Squad can reopen a
  # pass or take back a rejection. Never undoes what our own reviewers decided.
  def apply_fraud_review!(project, as_of:)
    with_lock do
      next if telescreen_project_id != project.id
      next if fraud_checked_at && fraud_checked_at > as_of # something newer was applied meanwhile
      next unless fraud_review? || fraud_passed? || fraud_rejected?

      case project.verdict
      when :waiting then fraud_changed!("fraud_review", "fraud_reopened", project, as_of)
      when :passed then fraud_changed!("fraud_passed", "fraud_reviewed", project, as_of)
      when :rejected then fraud_changed!("rejected", "fraud_rejected", project, as_of)
      when :withdrawn
        fraud_changed!("pending", "fraud_withdrawn", project, as_of)
        update!(telescreen_project_id: nil, fraud_sent_at: nil)
      end
    end
  end

  # Turned down on Telescreen, not by one of our reviewers.
  def fraud_rejected?
    rejected? && reviews.where(action: %w[ rejected fraud_rejected ]).last&.action == "fraud_rejected"
  end

  # They took hours off but we weren't told how many: the event's review field
  # is missing, or was left blank.
  def fraud_deduction_missing? = fraud_result == "pass_with_deduction" && fraud_deduction_seconds.to_i.zero?

  # Asks Hackatime how far it trusts the maker, if the last answer is old. The
  # error, if it won't say.
  def refresh_trust
    user.refresh_hackatime_trust! if in_review? && user.hackatime_trust_stale?
    nil
  rescue Hackatime::Error => error
    Rails.logger.warn("[hackatime] trust level for user #{user_id}: #{error.class} #{error.message}")
    error
  end

  # A red flag nobody's dismissed: it has to be looked into before the ship can
  # go any further (sending it back or rejecting it is still fine).
  def held? = flags.open.danger.exists?

  # Brings the flags up to date with what we know now. A decided ship keeps
  # the ones it had. Call it before relying on held?.
  def sync_flags!
    with_lock { ShipFlag.sync_trust!(self, user.hackatime_trust_level) if in_review? }
  end

  # A reviewer says why a flag is fine for this ship. Red flags take an admin.
  def dismiss_flag!(flag, reviewer, reason:)
    reason = check_review!(reviewer, reason)
    raise NotReviewable, "Say why in at least #{ShipFlag::DISMISS_REASON_MIN} characters." if reason.length < ShipFlag::DISMISS_REASON_MIN

    with_lock do
      raise NotReviewable, "This ship is already #{status_phrase}." unless in_review?

      flag = flags.find(flag.id) # as it is now: it may have turned red
      raise NotReviewable, "That flag was already dismissed." if flag.dismissed?
      raise NotReviewable, "Only admins can dismiss a red flag." if flag.danger? && !reviewer.admin?

      flag.update!(dismissed_by: reviewer, dismissed_at: Time.current, dismiss_reason: reason)
      reviews.create!(reviewer:, action: "flag_dismissed", note: "#{flag.title}: #{reason}")
    end
    self
  end

  def reviewable_by?(user) = user&.can_review? && user_id != user.id

  # The streak bonus from finished days no earlier ship has claimed: each
  # day's Rival hours × (its multiplier − 1), rounded to whole pawns. Paid
  # with the ship's pawns once it's reviewed.
  def claim_streak_bonus!
    ActivitySync.new(user).recompute
    days = user.daily_activities.unpaid.where(day: ...user.today).where("multiplier > 1 AND seconds > 0")
    pawns = (days.sum("seconds * (multiplier - 1)") / 3600).round
    days.update_all(ship_id: id, updated_at: Time.current)
    update!(streak_bonus_pawns: pawns)
  end

  private

  # Moves a ship to `status`, recording who decided and why. Locked first, so
  # two reviewers clicking at once can't both decide it. One the Fraud Squad
  # had finished with is closed on Telescreen too, or it'd wait there forever.
  def review!(reviewer, status, note:)
    note = check_review!(reviewer, note)

    close_on_telescreen = with_lock do
      raise NotReviewable, "This ship is already #{status_phrase}." unless reviewable?

      from_fraud = fraud_passed?
      reviews.create!(reviewer:, action: status, note:)
      update!(status:, review_note: note, reviewed_at: Time.current)
      yield if block_given?
      from_fraud
    end
    RecordTelescreenOutcomeJob.perform_later(telescreen_project_id, "rejected", "#{status_label}: #{note}") if close_on_telescreen
    self
  end

  # Records what Telescreen says, if it's news. Called with the ship locked.
  def fraud_changed!(status, action, project, as_of)
    decided = project.verdict.in?(%i[ passed rejected ])
    assign_attributes(
      status:,
      fraud_result: (project.result if decided),
      fraud_deduction_seconds: (project.deduction_seconds&.clamp(0, hackatime_seconds) if decided),
      fraud_note: (project.note if decided),
      fraud_decided_at: (project.decided_at if decided))
    return unless changed?

    assign_attributes(review_note: status == "rejected" ? FRAUD_REJECTED_NOTE : nil,
                      reviewed_at: status == "rejected" ? Time.current : nil) if status_changed?
    reviews.create!(action:, note: (FRAUD_RESULTS[fraud_result] if status == "fraud_passed"))
    update!(fraud_checked_at: as_of)
  end

  # Whether they may review it with this note, which comes back tidied up.
  def check_review!(reviewer, note)
    check_reviewer!(reviewer)
    note = note.to_s.strip
    raise NotReviewable, "Say why in the note." if note.blank?
    raise NotReviewable, "Keep the note under #{REVIEW_NOTE_MAX_LENGTH} characters." if note.length > REVIEW_NOTE_MAX_LENGTH
    note
  end

  def check_reviewer!(reviewer)
    raise NotReviewable, "You can't review your own ship." if reviewer.id == user_id
    raise NotReviewable, "Only reviewers can review ships." unless reviewer.can_review?
  end

  # Finishes "This ship is already ...".
  def status_phrase = status_label.downcase_first
end
