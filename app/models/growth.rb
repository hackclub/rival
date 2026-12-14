# Who's coding, day by day, after Duolingo's growth model: every builder, every
# day of Rival, in one state by when they last coded, and how many moved from
# each state one day to each state the next. Coded on a day means
# ACTIVE_SECONDS or more on their Rival projects that day (DailyActivity, in
# their own time zone): less than a streak's 15 minutes, since this asks who
# showed up, not who did their bit.
#
# Only finished days are modelled (today's still filling in). It's worked out
# from the stored days each time, in one pass over each builder's days, and
# PublicStats caches it with the rest of the stats page.
class Growth
  ACTIVE_SECONDS = 5 * 60
  # Duolingo's states: the four that coded that day, then the three that
  # didn't, by how long it's been. A week is the day and the six before it, a
  # month the day and the 29 before it.
  STATES = %w[ new current reactivated resurrected at_risk_wau at_risk_mau dormant ].freeze
  ACTIVE_STATES = STATES.first(4).freeze
  WEEK_GAP = 6
  MONTH_GAP = 29
  # Rate => [state yesterday, state today], named as Duolingo names them.
  RATES = {
    "nurr" => %w[ new current ],
    "curr" => %w[ current current ],
    "rurr" => %w[ reactivated current ],
    "surr" => %w[ resurrected current ],
    "iwaurr" => %w[ at_risk_wau current ],
    "reactivation" => %w[ at_risk_mau reactivated ],
    "resurrection" => %w[ dormant resurrected ],
    "wau_loss" => %w[ at_risk_wau at_risk_mau ],
    "mau_loss" => %w[ at_risk_mau dormant ]
  }.freeze
  # Daily rates are noisy with a program this size, so the rates shown pool a
  # week.
  RATE_WINDOW = 7

  # One day: how many builders sat in each state, and how many moved from each
  # state the day before into each state today (`transitions[from][to]`).
  Day = Data.define(:date, :counts, :transitions) do
    def count_for(state) = counts.fetch(state, 0)
    def dau = ACTIVE_STATES.sum { count_for(it) }
    def wau = dau + count_for("at_risk_wau")
    def mau = wau + count_for("at_risk_mau")

    # Builders who were in `from` yesterday, or nil if there were none.
    def users_leaving(from) = transitions.fetch(from, {}).values.sum.nonzero?
  end

  # A builder's state on a day, given how many days it's been since they last
  # coded before it (nil if they never had: their first day) and whether they
  # coded that day.
  def self.state(gap, coded:)
    return "new" if gap.nil?

    if coded
      gap <= WEEK_GAP ? "current" : gap <= MONTH_GAP ? "reactivated" : "resurrected"
    else
      gap <= WEEK_GAP ? "at_risk_wau" : gap <= MONTH_GAP ? "at_risk_mau" : "dormant"
    end
  end

  # The model up to the end of the day before `today`.
  def initialize(today: Date.current)
    @today = today
  end

  # A Day for every finished day of Rival so far, oldest first.
  def days
    walk
    @days
  end

  def latest = days.last

  # Each rate pooled over the RATE_WINDOW days ending that day: who left a
  # state over the window, and where to.
  def pooled_rates
    days.each_index.map do |index|
      window = days[[ index - RATE_WINDOW + 1, 0 ].max..index]
      RATES.keys.to_h { [ it.to_sym, pooled_rate(window, it) ] }.merge(date: days[index].date)
    end
  end

  # Everything the stats page draws, as plain values (it's cached). Days still
  # to come are there too, with nothing in them, so the charts line up with
  # the hours chart; today is in `today`, as far as it's got.
  def to_h
    rates = pooled_rates.index_by { it[:date] }
    by_date = days.index_by(&:date)
    {
      active_minutes: ACTIVE_SECONDS / 60,
      days: Program::DATES.map { row(it, by_date[it]) },
      today: (row(@today, today_so_far) if Program::DATES.cover?(@today)),
      rates: Program::DATES.map { rates[it] || { date: it } },
      latest: latest && { date: latest.date, dau: latest.dau, wau: latest.wau, mau: latest.mau, curr: rates[latest.date][:curr] },
      projections: Simulator::SIGNUPS.index_with { projection(it) }
    }
  end

  private

  def finished = Program::DATES.begin..[ @today - 1, Program::DATES.end ].min

  def today_so_far
    walk
    @today_so_far
  end

  # One pass over each builder's days, oldest first, counting their state on
  # every day from their first (and today's, kept apart: its transitions
  # would move as the day fills in).
  def walk
    return if @days

    counts = Hash.new { |hash, date| hash[date] = Hash.new(0) }
    transitions = Hash.new { |hash, date| hash[date] = Hash.new { |inner, from| inner[from] = Hash.new(0) } }
    last_day = [ @today, Program::DATES.end ].min

    coded_dates_by_user.each_value do |dates|
      next_index = 0
      last_coded = previous = nil
      (dates.first..last_day).each do |date|
        coded = dates[next_index] == date
        next_index += 1 if coded
        state = self.class.state(last_coded && (date - last_coded).to_i, coded:)
        counts[date][state] += 1
        transitions[date][previous][state] += 1 if previous && date != @today
        previous = state
        last_coded = date if coded
      end
    end

    @days = finished.map { Day.new(date: it, counts: plain(counts.fetch(it, {})), transitions: plain(transitions.fetch(it, {}))) }
    @today_so_far = Day.new(date: @today, counts: plain(counts.fetch(@today, {})), transitions: {})
  end

  # Without the default blocks, which can't be cached.
  def plain(hash) = hash.to_h { |key, value| [ key, value.is_a?(Hash) ? plain(value) : value ] }

  # The days each builder coded ACTIVE_SECONDS or more, sorted (one row per
  # person per day). Red-flagged Hackatime accounts are left out, as in the
  # standings.
  def coded_dates_by_user
    DailyActivity.joins(:user).merge(User.rankable)
                 .where(day: Program::DATES.begin..[ @today, Program::DATES.end ].min, seconds: ACTIVE_SECONDS..)
                 .order(:day).pluck(:user_id, :day)
                 .group_by(&:first).transform_values { |rows| rows.map(&:last) }
  end

  # A day's numbers, or nil for each until the day's done.
  def row(date, day)
    { date:, future: day.nil?, dau: day&.dau, wau: day&.wau, mau: day&.mau, **STATES.to_h { [ it.to_sym, day&.count_for(it) ] } }
  end

  def pooled_rate(window, rate)
    from, to = RATES.fetch(rate)
    leaving = window.sum { it.users_leaving(from).to_i }
    return if leaving.zero?

    window.sum { it.transitions.fetch(from, {}).fetch(to, 0) }.fdiv(leaving)
  end

  # DAU projected from the latest day to the end of Rival, with nothing changed
  # and with each rate improved. Not until the rates have seen someone who'd
  # coded two days running face a third: before that, the model's only guess
  # for them is that they all leave.
  def projection(signups)
    return if latest.nil? || latest.date >= Program::DATES.end
    return unless days.last(Simulator::WINDOW).any? { it.users_leaving("current") }

    simulator = Simulator.new(days, signups:, horizon: (Program::DATES.end - latest.date).to_i)
    levers = simulator.levers
    shown = levers.first(Simulator::PROJECTED_LEVERS)
    history = days.map { { date: it.date, actual: it.dau } }
    history.last.merge!(baseline: latest.dau, **shown.to_h { [ it.rate.to_sym, latest.dau ] })
    future = simulator.baseline.each_index.map do |index|
      { date: latest.date + index + 1, baseline: simulator.baseline[index].round,
        **shown.to_h { [ it.rate.to_sym, it.daily_dau[index].round ] } }
    end
    {
      new_per_day: simulator.new_per_day, signups_per_dau: simulator.signups_per_dau,
      baseline_dau: simulator.baseline_dau, rows: history + future,
      levers: levers.map { it.to_h.except(:daily_dau) }
    }
  end
end
