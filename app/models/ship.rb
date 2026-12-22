# A project as it was when it was shipped: what it said, where it lives and the
# Hackatime time behind it, kept even if the project changes or is deleted.
class Ship < ApplicationRecord
  STATUSES = %w[ pending ].freeze

  # Why a ready project still couldn't ship; the message is for the person.
  class NotShippable < StandardError; end

  # Hack Club Auth says they're not eligible for YSWS programs (User#ysws_ineligible?).
  INELIGIBLE = "You're not eligible for this program. If you think that's a mistake, ask in #rival."
  INELIGIBLE_TODO = "you're not eligible, ask in #rival if you think that's a mistake"

  belongs_to :user
  belongs_to :project, optional: true
  has_many :daily_activities, dependent: :nullify # the days whose streak bonus it carries

  scope :pending, -> { where(status: "pending") }

  validates :name, :description, :repo_url, :demo_url, presence: true
  validates :status, inclusion: { in: STATUSES }

  def hackatime_hours = (hackatime_seconds / 3600.0).round(1)

  # Which of `among` (Hackatime project names) any of the user's ships
  # already counted, whether or not its project still exists.
  def self.claimed_hackatime_projects(user, among:)
    return [] if among.empty?

    user.ships.where("hackatime_projects && ARRAY[?]::varchar[]", among).pluck(:hackatime_projects).flatten.uniq & among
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
    ship = user.with_lock do
      project.lock!
      raise NotShippable, "#{project.name} is already shipped." if project.ships.exists?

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
      ship
    end
    Shoutout.ship!(ship)
    ship
  end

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
end
