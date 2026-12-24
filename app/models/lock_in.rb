# Locking in a week: someone picks one of their projects and a number of
# hours (TIERS), and promises to ship it by the end of the week. Hit the
# hours on that project and ship it, and they get the tier's bonus pawns.
# Missing costs nothing.
#
# The week is the standings' week (Monday to Sunday). Hours count from the
# day they locked in, on that project's Hackatime projects only, with no
# streak multiplier (the streak pays its own bonus). Any ship of the project
# from locking in to the week's end counts.
#
# It can't be changed or dropped once made. A week is settled (and paid, if
# met) once it's been over for Standings::AWARD_AFTER: from the rival task, or
# from Projects and Standings in case the task didn't run.
class LockIn < ApplicationRecord
  # Target hours => bonus pawns. At $4 a pawn, with the hours' own pawns,
  # these come to about $5.60, $6 and $6.50 an hour, under the budget.
  TIERS = { 20 => 8, 30 => 15, 40 => 25 }.freeze

  belongs_to :user
  belongs_to :project, optional: true

  scope :unsettled, -> { where(settled_at: nil) }
  scope :settled, -> { where.not(settled_at: nil) }

  validates :target_hours, inclusion: { in: TIERS.keys, message: "must be #{TIERS.keys.to_sentence(last_word_connector: " or ")}" }
  validates :week_start, uniqueness: { scope: :user_id, message: "is already locked in" }
  validate :project_is_theirs_and_tracked, on: :create

  def self.current_for(user) = find_by(user:, week_start: Standings.current_week_start)

  # Locks in this week for `user`, and tells #rival (Shoutout).
  def self.lock!(user:, project_id:, target_hours:)
    project = user.projects.find_by(id: project_id)
    target_hours = target_hours.to_i
    create!(user:, project:, target_hours:, bonus_pawns: TIERS.fetch(target_hours, 0),
            week_start: Standings.current_week_start, locked_on: user.today)
      .tap { Shoutout.lock_in!(it) }
  end

  # Settles every week that's been over for Standings::AWARD_AFTER (late
  # Hackatime data in by then) and isn't settled yet.
  def self.settle_due! = due.find_each(&:settle!)

  # Unsettled weeks that have been over for Standings::AWARD_AFTER.
  def self.due = unsettled.where(week_start: ..((Time.current.utc - Standings::AWARD_AFTER).to_date - 7))

  def week = week_start..(week_start + 6)
  def ends_at = (week_start + 7).in_time_zone("UTC")
  def target_seconds = target_hours * 3600
  def days_left = [ (week_start + 6 - user.today).to_i + 1, 0 ].max
  def settled? = settled_at.present?
  def met? = paid_pawns.to_i.positive?

  # Seconds on the project's Hackatime projects since locking in.
  def counted_seconds
    return seconds if settled?
    return 0 unless project

    names = project.hackatime_projects
    user.daily_activities.where(day: locked_on..week.last).sum do |row|
      row.hackatime_seconds.sum { |name, secs| names.include?(name) ? secs.to_i : 0 }
    end
  end

  def hours_done? = counted_seconds >= target_seconds
  # A ship sent back for changes doesn't count: it's as if it was never shipped.
  def shipped? = project.present? && project.ships.standing.where(created_at: created_at...ends_at).exists?

  # Checks the finished week and pays the bonus if it was met. Once.
  def settle!
    raise ArgumentError, "That week isn't over yet" if ends_at > Time.current

    with_lock do
      next if settled?

      counted = counted_seconds
      met = counted >= target_seconds && shipped?
      update!(settled_at: Time.current, seconds: counted, paid_pawns: met ? bonus_pawns : 0)
      if met
        PawnTransaction.apply!(user:, amount: bonus_pawns,
                               reason: "Locked in #{target_hours} hours and shipped #{project.name}, week of #{week_start.to_fs(:long)}")
      end
    end
  end

  private

  def project_is_theirs_and_tracked
    if project.nil? || project.user_id != user_id
      errors.add(:project, "must be one of yours")
    elsif project.hackatime_projects.empty?
      errors.add(:project, "needs its Hackatime projects picked first, so its hours can count")
    end
  end
end
