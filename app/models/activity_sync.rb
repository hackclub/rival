# Asks Hackatime what someone coded each day since they could start, and
# keeps it in daily_activities, then works out their streak again.
#
# A day is asked for until it's been over for a couple of hours (late
# heartbeats), then left alone. At most MAX_DAYS_PER_SYNC days are asked per
# sync, oldest first, so a long gap fills in over a few syncs.
class ActivitySync
  MAX_DAYS_PER_SYNC = 21
  SETTLE_AFTER = 2.hours
  # How often a page may ask again for the same person.
  FRESH_FOR = 10.minutes

  def self.call(user, force: false) = new(user).call(force:)

  def initialize(user)
    @user = user
  end

  # Returns the user's Streak. Hackatime being down just means older data.
  def call(force: false)
    if @user.hackatime_linked? && (force || stale?)
      fetch_days
      @user.update_columns(activity_synced_at: Time.current)
    end
    recompute
  rescue Hackatime::Expired
    recompute
  rescue Hackatime::Error => e
    Rails.logger.warn("ActivitySync for user #{@user.id}: #{e.message}")
    recompute
  end

  # The streak from what's stored, without asking Hackatime. Also stores each
  # day's Rival seconds and multiplier, and the streak on the user.
  def recompute
    names = @user.rival_hackatime_projects.to_set
    rows = @user.daily_activities.order(:day).to_a
    rows.each { it.seconds = it.hackatime_seconds.sum { |name, seconds| names.include?(name) ? seconds.to_i : 0 } }

    streak = Streak.new(rows.to_h { [ it.day, it.seconds ] }, today: @user.today)
    rows.each do |row|
      row.multiplier = streak.day(row.day)&.multiplier || 1
      row.save! if row.changed?
    end

    days_before = @user.streak_days
    longest = [ @user.longest_streak_days, streak.longest ].max
    if days_before != streak.days || @user.longest_streak_days != longest
      @user.update_columns(streak_days: streak.days, longest_streak_days: longest)
    end
    Shoutout.promotion!(@user, streak, days_before:) if streak.days > days_before
    streak
  end

  private

  def stale? = @user.activity_synced_at.nil? || @user.activity_synced_at < FRESH_FOR.ago

  def fetch_days
    zone = @user.zone
    first = [ Hackatime::START_DATE, @user.created_at.in_time_zone(zone).to_date - 1 ].max
    known = @user.daily_activities.pluck(:day, :fetched_at).to_h

    due = (first..@user.today).select do |day|
      fetched = known[day]
      fetched.nil? || fetched < zone.local(day.year, day.month, day.day).tomorrow + SETTLE_AFTER
    end

    due.first(MAX_DAYS_PER_SYNC).each do |day|
      starts = zone.local(day.year, day.month, day.day)
      seconds = Hackatime.seconds_by_project(@user, from: starts, to: starts.tomorrow)
      DailyActivity.upsert(
        { user_id: @user.id, day:, hackatime_seconds: seconds, fetched_at: Time.current },
        unique_by: %i[ user_id day ], update_only: %i[ hackatime_seconds fetched_at ])
    end
  end
end
