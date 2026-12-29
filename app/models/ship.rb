# A project as it was when it was shipped: what it said, where it lives and the
# Hackatime time behind it, kept even if the project changes or is deleted.
class Ship < ApplicationRecord
  # pending: waiting for a reviewer. fraud_review: with the Fraud Squad
  # (Telescreen). fraud_passed: back from them, for a reviewer's last word.
  # approved: final; its pawns are paid and it goes to Unified.
  # changes_requested: sent back; the project can be changed and shipped again,
  # as a new ship. rejected: final. Makers only see "In review" for the first three.
  STATUSES = %w[ pending fraud_review fraud_passed approved changes_requested rejected ].freeze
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
  BANNED_MAKER = "Its maker is banned, so it can't go any further. You can still reject it."
  INELIGIBLE_TODO = "you're not eligible, ask in #rival if you think that's a mistake"

  belongs_to :user
  belongs_to :project, optional: true
  has_many :daily_activities, dependent: :nullify # the days whose streak bonus it carries
  has_many :reviews, -> { order(:created_at, :id) }, class_name: "ShipReview", dependent: :delete_all
  has_one :payout, class_name: "PawnTransaction", dependent: :nullify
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
    raise NotShippable, INELIGIBLE if user.ysws_ineligible? || user.banned?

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

  # The most it can be approved for: what it shipped with, less what the Fraud
  # Squad took off.
  def approvable_seconds = hackatime_seconds - fraud_deduction_seconds.to_i
  # As hours a person can type back. Rounded down, so it's never over.
  def approvable_hours = (approvable_seconds / 3600.0).floor(2)

  # What it pays, or would now: a pawn for each full hour, counting what was
  # left over from the maker's earlier ships, plus its streak bonus. Stored
  # once it's approved, since what's left over moves on.
  def hour_pawns = super || (user.pawn_seconds_carry + approvable_seconds) / 3600
  def pawns = hour_pawns + streak_bonus_pawns

  # Lock-ins on its project that approving it could pay (LockIn.pay_for!).
  def open_lock_ins = project ? project.lock_ins.unsettled.where(pays_on_approval: true).order(:id) : LockIn.none

  # The last word: pays the maker and sends the ship on to Unified. `note` is
  # the case for it (for Unified, not the maker). A reviewer can approve fewer
  # hours than were left after fraud review, saying why, but never more.
  #
  # Telescreen is asked again first: a pass can be reopened without us hearing
  # of it, and pawns can't be taken back once they're spent.
  def approve!(reviewer, hours:, note:, time_note: nil)
    note = check_review!(reviewer, note)
    hours = Float(hours.to_s, exception: false)
    raise NotReviewable, "Say how many hours to approve it for." unless hours&.finite? && hours.positive?
    time_note = time_note.to_s.strip.presence
    raise NotReviewable, "Keep the reason under #{REVIEW_NOTE_MAX_LENGTH} characters." if time_note.to_s.length > REVIEW_NOTE_MAX_LENGTH

    recheck_fraud_review!
    refresh_trust

    lock_in_pawns = 0
    with_lock do
      raise NotReviewable, "Only a ship that's back from fraud review can be approved. This one is #{status_phrase}." unless fraud_passed?
      raise NotReviewable, BANNED_MAKER if user.banned?
      sync_flags!
      raise NotReviewable, "It has a red flag, which an admin has to dismiss first." if held?

      seconds = approved_seconds_for(hours, time_note)
      reviews.create!(reviewer:, action: "approved", note:)
      update!(status: "approved", approved_seconds: seconds, approved_time_note: (time_note if seconds < approvable_seconds),
              review_note: nil, reviewed_at: Time.current)
      lock_in_pawns = LockIn.pay_for!(self) # before the maker's row is locked (LockIn.pay_for!)
      update!(hour_pawns: bank_hours!(seconds))
      if pawns.positive?
        PawnTransaction.apply!(user:, amount: pawns, admin: reviewer, ship: self, reason: payout_reason)
      end
    end
    RecordTelescreenOutcomeJob.perform_later(telescreen_project_id, "approved")
    SubmitToUnifiedJob.perform_later(id)
    NotifyShipApprovedJob.perform_later(id, lock_in_pawns)
    self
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
      raise NotReviewable, BANNED_MAKER if user.banned?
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
      next fraud_changed_after_approval!(project, as_of) if approved?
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
      raise NotReviewable, "This ship is already #{status_phrase}." unless in_review? || approved?

      flag = flags.find(flag.id) # as it is now: it may have turned red
      raise NotReviewable, "That flag was already dismissed." if flag.dismissed?
      raise NotReviewable, "Only admins can dismiss a red flag." if flag.danger? && !reviewer.admin?

      flag.update!(dismissed_by: reviewer, dismissed_at: Time.current, dismiss_reason: reason)
      reviews.create!(reviewer:, action: "flag_dismissed", note: "#{flag.title}: #{reason}")
      touch # so an approved ship is sent to Unified again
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
  # two reviewers clicking at once can't both decide it. Rejecting one the Fraud
  # Squad had passed is recorded on Telescreen too. Sending it back isn't: an
  # outcome there is final, and it's not turned down. It's shipped again as a
  # new submission, and the old one keeps its pass.
  def review!(reviewer, status, note:)
    note = check_review!(reviewer, note)

    passed_fraud_review = with_lock do
      raise NotReviewable, "This ship is already #{status_phrase}." unless reviewable?

      from_fraud = fraud_passed?
      reviews.create!(reviewer:, action: status, note:)
      update!(status:, review_note: note, reviewed_at: Time.current)
      yield if block_given?
      from_fraud
    end
    if rejected?
      RecordTelescreenOutcomeJob.perform_later(telescreen_project_id, "rejected", "#{status_label}: #{note}") if passed_fraud_review
      SubmitToUnifiedJob.perform_later(id)
    end
    NotifyShipSentBackJob.perform_later(id)
    self
  end

  # What Telescreen says right now, applied, or a refusal if it won't say.
  def recheck_fraud_review!
    raise NotReviewable, "Only a ship that's back from fraud review can be approved. This one is #{status_phrase}." unless fraud_passed?

    as_of = Time.current
    apply_fraud_review!(Telescreen.project(telescreen_project_id), as_of:)
  rescue Telescreen::Error => error
    Rails.logger.warn("[telescreen] checking ship #{id} before approval: #{error.message}")
    raise NotReviewable, "Telescreen couldn't confirm it still passes, so nothing was approved. Try again in a minute."
  end

  # The time `hours` stands for, if it's allowed.
  def approved_seconds_for(hours, time_note)
    limit = approvable_hours
    raise NotReviewable, "It can be approved for #{limit} hours at most." if hours > limit
    if fraud_deduction_missing? && hours >= limit
      raise NotReviewable, "The Fraud Squad took hours off. Look up how many on Telescreen, and approve what's left."
    end
    return approvable_seconds if hours >= limit
    raise NotReviewable, "Say why it's fewer than #{limit} hours." if time_note.blank?

    (hours * 3600).round
  end

  # Adds `seconds` to what's left over from the maker's earlier ships, and takes
  # the full hours out. Their row stays locked until the approval is saved.
  def bank_hours!(seconds)
    user.with_lock do
      hours, left_over = (user.pawn_seconds_carry + seconds).divmod(3600)
      user.update_columns(pawn_seconds_carry: left_over, updated_at: Time.current)
      hours
    end
  end

  def payout_reason
    bonus = " + #{streak_bonus_pawns} streak bonus" if streak_bonus_pawns.positive?
    "Shipped #{name}: #{hour_pawns} for its hours#{bonus}"
  end

  # The Fraud Squad changed its mind once the pawns were paid. They stay paid
  # (they may be spent), but it gets a red flag for an admin, and isn't ticked
  # for Unified while that's open.
  def fraud_changed_after_approval!(project, as_of)
    return unless ShipFlag.sync_late_rejection!(self, project.verdict == :rejected)

    Rails.logger.warn("[telescreen] ship #{id} was #{project.verdict} after it was approved")
    reviews.create!(action: project.verdict == :rejected ? "fraud_rejected" : "fraud_reopened", note: "After it was approved here.")
    update!(fraud_checked_at: as_of)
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
