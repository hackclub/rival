# Made-up players for the standings while someone is on Mr. P's tour, so the
# board has a race to show and nobody real is shown to them. Never stored,
# never ranked for real, never paid: once the tour is done they're gone.
class Standings::Demo
  # [ name, hours over a full week, streak days ]
  PLAYERS = [
    [ "Orpheus", 41, 40 ], [ "Heidi", 33, 31 ], [ "bunnyguy", 27, 22 ], [ "Phthallo", 21, 15 ],
    [ "John Hack Club", 16, 12 ], [ "Chris Flyer", 12, 8 ], [ "Min Woffod", 9, 6 ], [ "Zach Latte", 7, 4 ],
    [ "Car Keys", 5, 3 ], [ "Shr the Goat", 4, 2 ], [ "Munan Sharma", 3, 1 ], [ "Daamin Hindustani", 1.5, 1 ],
    [ "Evan Tributary", 0.7, 0 ]
  ].freeze

  # Stands in for a User wherever the standings show one.
  Player = Data.define(:display_name, :streak_days) do
    def id = nil
    def longest_streak_days = streak_days
    def streak_piece = Streak.piece_for(streak_days)
  end

  LastWeekAward = Data.define(:place, :user)

  def self.players = PLAYERS.map { |name, _, days| Player.new(display_name: name, streak_days: days) }

  # This week's standings: the demo players, with their hours so far this
  # week (a share of a full week's, so Monday isn't 41 hours in), and `user`
  # with their own real hours.
  def self.standings(user)
    week_start = Standings.current_week_start
    share = ((Time.current.utc.to_date - week_start).to_i + 1) / 7.0
    seconds = PLAYERS.zip(players).map { |(_, hours, _), player| [ player, (hours * 3600 * share).round ] }
    own = DailyActivity.where(user:, day: week_start..(week_start + 6)).sum(Arel.sql("seconds * multiplier")).round
    seconds << [ user, own ]
    ranked = seconds.sort_by { |player, secs| [ -secs, player.equal?(user) ? 1 : 0 ] }
    Standings.new(week_start, entries: ranked.each_with_index.map { |(player, secs), i| Standings::Entry.new(rank: i + 1, user: player, seconds: secs) })
  end

  def self.last_week_awards = players.first(3).zip([ 2, 1, 3 ]).map { |player, place| LastWeekAward.new(place:, user: player) }.sort_by(&:place)

  # The all-time tab: longest streaks, `user` among them if they have one.
  def self.all_time(user)
    (players + [ user ]).select { it.longest_streak_days.positive? }.sort_by { -it.longest_streak_days }
  end
end
