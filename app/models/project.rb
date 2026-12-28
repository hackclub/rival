class Project < ApplicationRecord
  include AcceptableImage

  SCREENSHOT_CONTENT_TYPES = AcceptableImage::CONTENT_TYPES
  SCREENSHOT_MAX_SIZE = AcceptableImage::MAX_SIZE
  NAME_MAX_LENGTH = 80
  DESCRIPTION_MAX_LENGTH = 2_000
  HACKATIME_PROJECTS_MAX = 20

  # One line of the "Ready to ship?" checklist.
  ShipRequirement = Data.define(:key, :label, :met, :todo)

  belongs_to :user
  has_many :ships, dependent: :nullify # ships are snapshots and outlive it
  has_many :ships_in_review, -> { in_review }, class_name: "Ship", inverse_of: :project
  # Not counting one sent back for changes (Ship.standing).
  has_many :standing_ships, -> { standing }, class_name: "Ship", inverse_of: :project

  has_many :lock_ins, dependent: :nullify

  has_one_attached :screenshot do |attachable|
    # Resized to fit, never cropped: screenshots come in every shape and
    # people need to see all of theirs.
    attachable.variant :card, resize_to_limit: [ 800, 450 ], format: :webp
    attachable.variant :hero, resize_to_limit: [ 1600, 1600 ], format: :webp
    # For ship alerts in Slack, which can't show WebP (Shoutout::Message).
    attachable.variant :slack, resize_to_limit: [ 1200, 675 ], format: :png
  end

  normalizes :name, with: ->(value) { value.squish }
  normalizes :description, with: ->(value) { value.strip }
  normalizes :repo_url, with: ->(value) { GithubRepo.parse(value)&.url || value.strip.presence }
  normalizes :demo_url, with: ->(value) { normalize_web_url(value) }
  # From the form's checkboxes, which send a blank so unticking them all works.
  normalizes :hackatime_projects, with: ->(names) { Array(names).map { it.to_s.strip }.compact_blank.uniq }

  validates :name, presence: true, length: { maximum: NAME_MAX_LENGTH }
  validates :description, presence: true, length: { maximum: DESCRIPTION_MAX_LENGTH }
  validate :repo_url_is_a_public_github_repo, if: -> { repo_url.present? && will_save_change_to_repo_url? }
  validate :demo_url_is_a_web_address, if: -> { demo_url.present? }
  validates_image :screenshot
  validates :hackatime_projects, length: { maximum: HACKATIME_PROJECTS_MAX, message: "can be at most %{count}" }
  validate :hackatime_projects_are_theirs_to_pick, if: -> { will_save_change_to_hackatime_projects? }
  validate :unchanged_once_shipped, on: :update
  # Deleting a shipped project would free its Hackatime projects to ship again.
  # Deleting their whole account still takes it.
  before_destroy :keep_once_shipped, unless: :destroyed_by_association

  def self.normalize_web_url(value)
    value = value.strip
    return nil if value.empty?
    value.match?(%r{\A[a-z][a-z0-9+.-]*://}i) ? value : "https://#{value}"
  end

  def repo = GithubRepo.parse(repo_url)

  # Shipped and waiting for review. Uses ships_in_review when preloaded.
  def in_review? = ships_in_review.loaded? ? ships_in_review.any? : ships_in_review.exists?

  # What a project needs before it can ship. The page and the server both use
  # this, so the Ship button can't be enabled by editing the HTML. `todo`
  # finishes the sentence "Before shipping, ...".
  def ship_requirements
    [
      ShipRequirement.new(:repo_url, "GitHub repo", repo_url.present?, "add its GitHub repo"),
      ShipRequirement.new(:screenshot, "Screenshot", screenshot.attached?, "add a screenshot"),
      ShipRequirement.new(:demo_url, "Demo link", demo_url.present?, "add a demo link"),
      ShipRequirement.new(:hackatime, "Hackatime projects", hackatime_linked? && hackatime_projects.any?,
                          hackatime_linked? ? "pick its Hackatime projects" : "link Hackatime and pick its projects"),
      ShipRequirement.new(:eligible, "YSWS eligibility", !user.ysws_ineligible?, Ship::INELIGIBLE_TODO)
    ]
  end

  def ready_to_ship? = ship_requirements.all?(&:met)

  # Once shipped it's frozen: what was shipped is what gets reviewed, and its
  # Hackatime projects stay claimed for good, unless a reviewer sends it back
  # for changes. Uses standing_ships when preloaded.
  def shipped? = standing_ships.loaded? ? standing_ships.any? : standing_ships.exists?

  # Its newest ship, to show how review went. Uses ships when preloaded.
  def latest_ship = ships.loaded? ? ships.max_by { [ it.created_at, it.id ] } : ships.order(:created_at, :id).last

  delegate :hackatime_linked?, to: :user

  private

  def repo_url_is_a_public_github_repo
    repo = self.repo
    if repo.nil?
      errors.add(:repo_url, "must be a GitHub repository link, like https://github.com/you/your-bot")
    elsif !repo.exists?
      errors.add(:repo_url, "isn't a public repository on GitHub. Check the link, and that the repo is public.")
    end
  rescue GithubRepo::Unavailable => e
    Rails.logger.warn("[github] couldn't check #{repo_url}: #{e.message}")
    errors.add(:repo_url, "couldn't be checked because GitHub didn't answer. Try again in a moment.")
  end

  # Only names newly picked are checked, so one Hackatime stopped listing
  # doesn't block saving anything else (shipping checks them all again).
  def hackatime_projects_are_theirs_to_pick
    added = hackatime_projects - hackatime_projects_was.to_a
    return if added.empty?

    # Shipped time is spent: a ship keeps its claim even after its project is
    # gone, so the same hours can't ship twice.
    shipped = Ship.claimed_hackatime_projects(user, among: added)
    errors.add(:hackatime_projects, "#{shipped.to_sentence} was already shipped") if shipped.any?

    taken = user.projects.where.not(id: id).where("hackatime_projects && ARRAY[?]::varchar[]", added).pluck(:hackatime_projects).flatten & added - shipped
    errors.add(:hackatime_projects, "#{taken.to_sentence} already counts for another of your projects") if taken.any?

    unknown = added - Hackatime.projects(user).map(&:name)
    errors.add(:hackatime_projects, "#{unknown.to_sentence} isn't a Hackatime project you started since #{Hackatime::START_DATE.to_fs(:long)}") if unknown.any?
  rescue Hackatime::Expired
    errors.add(:hackatime_projects, "couldn't be checked: Hackatime stopped accepting your link. Link it again")
  rescue Hackatime::Error => e
    Rails.logger.warn("[hackatime] #{e.message}")
    errors.add(:hackatime_projects, "couldn't be checked because Hackatime didn't answer. Try again in a moment")
  end

  def unchanged_once_shipped
    return unless (changed? || attachment_changes.any?) && standing_ships.exists?

    errors.add(:base, "#{name_was} is shipped, so it can't be changed")
  end

  def keep_once_shipped
    return unless standing_ships.exists?

    errors.add(:base, "#{name} is shipped, so it can't be deleted")
    throw :abort
  end

  def demo_url_is_a_web_address
    uri = URI.parse(demo_url)
    valid = uri.is_a?(URI::HTTP) && uri.host.present? && uri.host.include?(".") && demo_url.length <= 2_000
    errors.add(:demo_url, "must be a web address, like https://your-bot.example.com") unless valid
  rescue URI::InvalidURIError
    errors.add(:demo_url, "must be a web address, like https://your-bot.example.com")
  end
end
