# The numbers on the public stats page (/stats): exact totals across everyone,
# and no names. Hours are each person's synced days (DailyActivity), so they
# lag Hackatime a little; red-flagged Hackatime accounts are left out of them,
# as in the standings. Who's coding each day, by state, is Growth's.
class PublicStats
  CACHE_FOR = 10.minutes
  # Orders that still stand.
  ORDERED = %w[ pending approved ].freeze
  MILESTONE_HOURS = [ 1, 10 ].freeze
  PRIZES_SHOWN = 8

  def self.cached
    Rails.cache.fetch("public_stats/v1", expires_in: CACHE_FOR) { new.to_h }
  end

  def initialize(today: Date.current)
    @today = today
  end

  def to_h
    { generated_at: Time.current, day: (@today - Program::STATS_DAY_ONE).to_i + 1,
      days: (Program::DATES.end - Program::STATS_DAY_ONE).to_i + 1,
      totals:, funnel:, daily:, growth: Growth.new(today: @today).to_h, prizes:, streaks: }
  end

  private

  def activity = DailyActivity.joins(:user).merge(User.rankable).where(day: Program::DATES, seconds: 1..)

  # Rival seconds per person, ever.
  def seconds_by_user = @seconds_by_user ||= activity.group(:user_id).sum(:seconds)

  def people_with_hours(hours) = seconds_by_user.count { |_, seconds| seconds >= hours * 3600 }

  def totals
    {
      builders: Project.distinct.count(:user_id),
      hours: hours(seconds_by_user.values.sum),
      shipped: Ship.standing.count, # a ship sent back and shipped again is one
      shipped_hours: hours(Ship.standing.sum(:hackatime_seconds)),
      prizes: Order.where(status: ORDERED).count
    }
  end

  # Signed in to ordering a prize, each step with how many people got there
  # and their share of everyone who signed in.
  def funnel
    steps = {
      "Signed in" => User.count,
      "Made a project" => Project.distinct.count(:user_id),
      "Linked Hackatime" => User.where.not(hackatime_uid: nil).where.not(hackatime_access_token: nil).count,
      "Picked its Hackatime projects" => Project.where("cardinality(hackatime_projects) > 0").distinct.count(:user_id),
      "Coded their first #{Streak::COUNTED_SECONDS / 60} minutes" => activity.where(seconds: Streak::COUNTED_SECONDS..).distinct.count(:user_id),
      **MILESTONE_HOURS.to_h { [ "Coded #{it == 1 ? "an hour" : "#{it} hours"}", people_with_hours(it) ] },
      "Shipped" => Ship.distinct.count(:user_id),
      "Ordered a prize" => Order.where(status: ORDERED).distinct.count(:user_id)
    }
    first = steps.values.first
    steps.map { |label, count| { label:, count:, share: (count.fdiv(first) if first.positive?) } }
  end

  # Hours coded each day of Rival, by everyone who coded that day.
  def daily
    days = activity.group(:day)
                   .pluck(:day, Arel.sql("SUM(daily_activities.seconds)"), Arel.sql("COUNT(DISTINCT daily_activities.user_id)"))
                   .to_h { |day, seconds, builders| [ day, [ seconds, builders ] ] }
    Program::DATES.map do |date|
      seconds, builders = days.fetch(date, [ 0, 0 ])
      { date:, future: date > @today, builders:, hours: hours(seconds) }
    end
  end

  # What people are saving for (their goal) and have ordered, by prize.
  def prizes
    saving = User.where.not(goal_shop_item_id: nil).group(:goal_shop_item_id).count
    ordered = Order.where(status: ORDERED).where.not(shop_item_id: nil).group(:shop_item_id).count
    names = ShopItem.where(id: saving.keys | ordered.keys).pluck(:id, :name).to_h
    names.map { |id, name| { label: name, saving: saving.fetch(id, 0), ordered: ordered.fetch(id, 0) } }
         .sort_by { [ -it[:saving], -it[:ordered], it[:label] ] }.first(PRIZES_SHOWN)
  end

  # Everyone's streak worked out fresh from their days (the one stored on each
  # person only moves when they visit), in their own time zone.
  def streaks
    days_by_user = activity.pluck(:user_id, :day, :seconds).group_by(&:first)
    lengths = User.where(id: days_by_user.keys).select(:id, :time_zone).map do |user|
      Streak.new(days_by_user[user.id].to_h { |_, day, seconds| [ day, seconds ] }, today: user.today).days
    end.select(&:positive?)
    {
      on_streak: lengths.size,
      longest: lengths.max,
      locked_in: LockIn.where(week_start: Standings.current_week_start).count,
      pieces: Streak::PIECES.map { |piece| { label: piece.name, from_day: piece.from_day, people: lengths.count { Streak.piece_for(it) == piece } } }
    }
  end

  def hours(seconds) = (seconds / 3600.0).round(1)
end
