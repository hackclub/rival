# Locking in a week: someone picks one of their projects and a number of
# hours (TIERS), and promises to ship it by the end of the week. Hit the
# hours on that project and ship it, and they get the tier's bonus pawns.
# Missing costs nothing.
#
# The bonus is paid once the ship is approved (Ship#approve!), however long the
# review takes: only the hours and the shipping have to be done by the week's
# end. Sent back for changes, it stays open for when the project is shipped
# again; rejected, it's missed. Ones made before that was the rule
# (pays_on_approval false) are paid when their week settles, as promised then.
#
# The week is the standings' week (Monday to Sunday). Hours count from the
# day they locked in, on that project's Hackatime projects only, with no
# streak multiplier (the streak pays its own bonus). Any ship of the project
# from locking in to the week's end counts.
#
# It can't be changed or dropped once made. Once a week has been over for
# Standings::AWARD_AFTER its hours are final (`seconds`), and it's settled as
# soon as the review is in: from the rival task, or from Projects and Standings
# in case the task didn't run.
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

  # Pays whoever locked in on the project of a ship that's just been approved,
  # if they've done it. Anything not done yet is left for its week to settle.
  # Called while approving. Every lock-in is locked before anyone's pawns
  # change, the same order as settle!, so the two can't deadlock. Returns the
  # bonus pawns it paid.
  def self.pay_for!(ship)
    return 0 unless ship.project_id

    open = unsettled.where(project_id: ship.project_id, pays_on_approval: true).order(:id).lock.to_a
    open.each(&:pay_if_met!).sum { it.paid_pawns.to_i }
  end

  # `user`'s finished weeks that only need their ship approved.
  def self.awaiting_review_for(user)
    user.lock_ins.unsettled.where(pays_on_approval: true, week_start: ...Standings.current_week_start)
        .includes(:project).order(:week_start).select(&:awaiting_review?)
  end

  # Settles every week that's been over for Standings::AWARD_AFTER (late
  # Hackatime data in by then), if its ship has been reviewed.
  def self.settle_due! = due.find_each(&:settle!)

  # Unsettled weeks that have been over for Standings::AWARD_AFTER.
  def self.due = unsettled.where(week_start: ..((Time.current.utc - Standings::AWARD_AFTER).to_date - 7))

  def week = week_start..(week_start + 6)
  def ends_at = (week_start + 7).in_time_zone("UTC")
  def target_seconds = target_hours * 3600
  def days_left = [ (week_start + 6 - user.today).to_i + 1, 0 ].max
  def settled? = settled_at.present?
  def met? = paid_pawns.to_i.positive?

  # Seconds on the project's Hackatime projects since locking in. Final once
  # the week has been judged, whatever happens to the project after.
  def counted_seconds
    return seconds if seconds
    return 0 unless project

    names = project.hackatime_projects
    user.daily_activities.where(day: locked_on..week.last).sum do |row|
      row.hackatime_seconds.sum { |name, secs| names.include?(name) ? secs.to_i : 0 }
    end
  end

  def hours_done? = counted_seconds >= target_seconds
  # A ship sent back for changes doesn't count: it's as if it was never shipped.
  def shipped? = project.present? && project.ships.standing.where(created_at: created_at...ends_at).exists?

  # Shipped by the deadline, even if a reviewer has sent it back since: how
  # long a review takes is up to us, not them.
  def shipped_in_time? = project.present? && project.ships.where(created_at: created_at...ends_at).exists?

  # Done, and only waiting for a review.
  def awaiting_review? = verdict == :waiting && !project.latest_ship.rejected?

  # Judges a finished week, and pays the bonus if it was met. Once: it stays
  # open while the ship is still in review.
  def settle!
    raise ArgumentError, "That week isn't over yet" if ends_at > Time.current

    with_lock do
      next if settled?

      update!(seconds: counted_seconds)
      result = verdict
      finish!(result) unless result == :waiting
    end
  end

  # Pays it if there's nothing left to wait for, even before the week is over.
  def pay_if_met!
    with_lock { finish!(:met) if !settled? && verdict == :met }
  end

  private

  # How it went, as things stand: :met, :missed or :waiting (for a review, or
  # because they're banned). A fraud rejection can be taken back, so it waits.
  def verdict
    return :waiting if user.banned?
    return hours_done? && shipped? ? :met : :missed unless pays_on_approval?
    return :missed unless hours_done? && shipped_in_time?

    ship = project.latest_ship
    if ship.approved? then hours_stand?(ship) ? :met : :missed
    elsif ship.rejected? && !ship.fraud_rejected? then :missed
    else :waiting
    end
  end

  # Whether the target still holds after what review took off the ship's hours.
  # We don't know which days those were, so it's enough that the week's hours
  # less all of it, or everything that was approved, reach the target.
  def hours_stand?(ship)
    taken_off = ship.hackatime_seconds - ship.approved_seconds
    [ counted_seconds - taken_off, ship.approved_seconds ].max >= target_seconds || taken_off.zero?
  end

  # Called with the lock-in locked.
  def finish!(result)
    met = result == :met
    update!(settled_at: Time.current, seconds: counted_seconds, paid_pawns: met ? bonus_pawns : 0)
    return unless met

    PawnTransaction.apply!(user:, amount: bonus_pawns,
                           reason: "Locked in #{target_hours} hours and shipped #{project.name}, week of #{week_start.to_fs(:long)}")
  end

  def project_is_theirs_and_tracked
    if project.nil? || project.user_id != user_id
      errors.add(:project, "must be one of yours")
    elsif project.shipped?
      errors.add(:project, "is already shipped, so pick one you haven't shipped yet")
    elsif project.hackatime_projects.empty?
      errors.add(:project, "needs its Hackatime projects picked first, so its hours can count")
    end
  end
end
