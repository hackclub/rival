# A project as it was when it was shipped: what it said, where it lives and the
# Hackatime time behind it, kept even if the project changes or is deleted.
class Ship < ApplicationRecord
  # pending: waiting for a reviewer. changes_requested: sent back; the
  # project can be changed and shipped again, as a new ship. rejected: final.
  STATUSES = %w[ pending changes_requested rejected ].freeze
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

  # A red flag nobody's dismissed: it has to be looked into before the ship can
  # go any further (sending it back or rejecting it is still fine).
  def held? = flags.open.danger.exists?

  # Brings the flags up to date with what we know now. A decided ship keeps
  # the ones it had. Call it before relying on held?.
  def sync_flags!
    with_lock { ShipFlag.sync_trust!(self, user.hackatime_trust_level) if pending? }
  end

  # A reviewer says why a flag is fine for this ship. Red flags take an admin.
  def dismiss_flag!(flag, reviewer, reason:)
    reason = check_review!(reviewer, reason)
    raise NotReviewable, "Say why in at least #{ShipFlag::DISMISS_REASON_MIN} characters." if reason.length < ShipFlag::DISMISS_REASON_MIN

    with_lock do
      raise NotReviewable, "This ship was already #{status_label}." unless pending?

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

  # Moves a pending ship to `status`, recording who decided and why. Locked
  # first, so two reviewers clicking at once can't both decide it.
  def review!(reviewer, status, note:)
    note = check_review!(reviewer, note)

    with_lock do
      raise NotReviewable, "This ship was already #{status_label}." unless pending?

      reviews.create!(reviewer:, action: status, note:)
      update!(status:, review_note: note, reviewed_at: Time.current)
      yield if block_given?
    end
    self
  end

  # Whether they may review it with this note, which comes back tidied up.
  def check_review!(reviewer, note)
    note = note.to_s.strip
    raise NotReviewable, "You can't review your own ship." if reviewer.id == user_id
    raise NotReviewable, "Only reviewers can review ships." unless reviewer.can_review?
    raise NotReviewable, "Say why in the note." if note.blank?
    raise NotReviewable, "Keep the note under #{REVIEW_NOTE_MAX_LENGTH} characters." if note.length > REVIEW_NOTE_MAX_LENGTH
    note
  end

  def status_label = status.humanize(capitalize: false)
end
