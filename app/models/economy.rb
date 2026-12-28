# The money behind pawns. Rival gets BUDGET_PER_HOUR for every hour coded and
# aims to spend about TARGET_PER_HOUR of it on prizes. A pawn is priced at
# PAWN_DOLLARS of prize cost, so a plain hour (one pawn) costs $4 and even a
# Queen's hour (×1.25) stays near $5. Streak bonuses and the weekly prizes
# are what lift the average toward the target.
module Economy
  BUDGET_PER_HOUR = 8.5
  TARGET_PER_HOUR = 4.5
  PAWN_DOLLARS = 4

  module_function

  # A ship counts for the time it was approved for, or shipped with until then.
  SHIP_SECONDS = Arel.sql("COALESCE(approved_seconds, hackatime_seconds)")

  # The price in pawns for a prize that costs us `cents`.
  def price_for(cents) = (cents / (PAWN_DOLLARS * 100.0)).ceil

  # How it's going: hours shipped, pawns owed for them (hours, streak bonus,
  # weekly prizes, lock-in bonuses) and what those pawns cost at PAWN_DOLLARS
  # each, per hour.
  # Plus what approved orders really cost, where the item's cost is known.
  Report = Data.define(:hours, :pawns, :dollars_per_hour, :orders_dollars) do
    def over_budget? = dollars_per_hour && dollars_per_hour > BUDGET_PER_HOUR
    def over_target? = dollars_per_hour && dollars_per_hour > TARGET_PER_HOUR
  end

  def report
    hours = Ship.counted.sum(SHIP_SECONDS) / 3600.0
    pawns = hours + Ship.counted.sum(:streak_bonus_pawns) + StandingsAward.sum(:pawns) + LockIn.sum(:paid_pawns)
    Report.new(
      hours: hours.round(1),
      pawns: pawns.round,
      dollars_per_hour: (hours.positive? ? (pawns * PAWN_DOLLARS / hours).round(2) : nil),
      orders_dollars: Order.where(status: "approved").sum(:cost_cents) / 100.0)
  end
end
