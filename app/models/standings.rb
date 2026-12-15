# The weekly standings: everyone on Rival, ranked by hours on their Rival
# projects this week (Monday to Sunday), with their streak bonus counted in
# (an hour at ×1.5 counts as an hour and a half). Shown by display name only.
# Nobody opts in or out; admins' red-flagged Hackatime accounts are left out.
#
# A finished week's top 3 get PRIZES pawns (award!), if they coded at least
# PRIZE_MIN_SECONDS that week: no prize for winning a quiet week with an hour.
# It runs from the rival:standings task, and from the page once AWARD_AFTER
# has passed, in case the task didn't.
class Standings
  PRIZES = [ 20, 15, 10 ].freeze # about $180 a week at Economy::PAWN_DOLLARS
  PRIZE_MIN_SECONDS = 10.hours.to_i # streak bonus counted, like the ranking
  AWARD_AFTER = 1.day # after the week ends, so late Hackatime data is in

  Entry = Data.define(:rank, :user, :seconds) do
    def hours = seconds / 3600.0
  end

  def self.current_week_start = Time.current.utc.to_date.beginning_of_week(:monday)

  attr_reader :week_start, :entries

  # `entries` given (Standings::Demo) are used as they are.
  def initialize(week_start = self.class.current_week_start, entries: nil)
    @week_start = week_start
    return @entries = entries if entries

    totals = DailyActivity.between(week).where("seconds > 0")
                          .group(:user_id).sum(Arel.sql("seconds * multiplier"))
    users = User.rankable.where(id: totals.keys).index_by(&:id)
    ranked = totals.filter_map { |id, seconds| [ users[id], seconds.round ] if users[id] }
                   .sort_by { |user, seconds| [ -seconds, user.id ] }
    @entries = ranked.each_with_index.map { |(user, seconds), i| Entry.new(rank: i + 1, user:, seconds:) }
  end

  def week = week_start..(week_start + 6)
  def ends_at = (week_start + 7).in_time_zone("UTC")
  def podium = entries.first(3)
  def size = entries.size
  def entry_for(user) = entries.find { it.user.id == user.id }

  # `user` and the `reach` people either side of them.
  def around(user, reach: 3)
    index = entries.index { it.user.id == user.id }
    return [] unless index
    entries[[ index - reach, 0 ].max..(index + reach)]
  end

  # The person just above `user`, to say how far behind they are.
  def ahead_of(user)
    entry = entry_for(user)
    entries[entry.rank - 2] if entry && entry.rank > 1
  end

  # Pays a finished week's top 3, once (one row per place), and announces the
  # podium in #rival (Shoutout, also once). Returns the awards.
  def self.award!(week_start)
    standings = new(week_start)
    raise ArgumentError, "That week isn't over yet" if standings.ends_at > Time.current

    awards = standings.podium.zip(PRIZES).filter_map do |entry, pawns|
      next if entry.seconds < PRIZE_MIN_SECONDS
      next if StandingsAward.exists?(week_start:, place: entry.rank)

      StandingsAward.transaction do
        award = StandingsAward.create!(user: entry.user, week_start:, place: entry.rank, pawns:, seconds: entry.seconds)
        PawnTransaction.apply!(user: entry.user, amount: pawns,
                               reason: "#{entry.rank.ordinalize} in the standings, week of #{week_start.to_fs(:long)}")
        award
      end
    rescue ActiveRecord::RecordNotUnique
      nil # paid by someone else just now
    end
    Shoutout.podium!(standings)
    awards
  end

  # Last week's prizes, if they're due and nobody has paid them yet.
  def self.award_last_week_if_due!
    last = current_week_start - 7
    return if Time.current < (last + 7).in_time_zone("UTC") + AWARD_AFTER
    return if StandingsAward.exists?(week_start: last)
    award!(last)
  end

  # Longest streaks ever, for the all-time tab.
  def self.all_time(limit: 50)
    User.rankable.where("longest_streak_days > 0").order(longest_streak_days: :desc, id: :asc).limit(limit)
  end
end
