# What someone coded on one day, in their own time zone, as Hackatime tells
# it (ActivitySync keeps these fresh). `seconds` is the part on their Rival
# projects; `multiplier` is what their streak made each of those hours worth.
class DailyActivity < ApplicationRecord
  belongs_to :user
  belongs_to :ship, optional: true

  scope :between, ->(range) { where(day: range) }
  scope :unpaid, -> { where(ship_id: nil) }

  # Extra pawn-seconds the streak earned this day (3600 make a pawn).
  def bonus_seconds = seconds * (multiplier - 1)
end
