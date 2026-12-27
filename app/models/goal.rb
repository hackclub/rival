# The prize someone is saving for, picked in Mr. P's tour or in the shop, and
# how close they are. What it says follows the research on goals:
#
# - Under halfway it counts what's saved ("12 pawns saved"); from halfway on
#   it counts what's left ("8 to go"). People push harder near the end when
#   they see what's left (goal gradient, small-area framing).
# - It never suggests a bigger prize midway: that throws away the momentum
#   near the end. Only once they can afford it does it offer two equal
#   choices: order it, or save the same pawns toward the next prize up.
# - No countdowns, no "you'll lose", nothing random.
class Goal
  attr_reader :user, :item

  def self.for(user)
    item = user.goal_shop_item
    new(user, item) if item&.available?
  end

  def initialize(user, item)
    @user = user
    @item = item
  end

  def price = item.price
  def saved = [ user.pawns, price ].min
  def to_go = [ price - user.pawns, 0 ].max
  def reached? = to_go.zero?
  def percent = (saved * 100.0 / price).floor
  def stage = reached? ? :reached : (percent >= 50 ? :closing : :building)

  # Hours left at their streak's multiplier (one pawn an hour at ×1).
  def hours_to_go(multiplier = 1) = (to_go / multiplier.to_f).ceil

  # Pawns from finished days of their streak that no ship has carried yet:
  # they come on top of the hours, once those are shipped and reviewed.
  def streak_bonus_on_the_way
    unshipped = user.daily_activities.unpaid.where(day: ...user.today).sum("seconds * (multiplier - 1)") / 3600
    unshipped.floor + user.ships.in_review.sum(:streak_bonus_pawns)
  end

  # The next prize up, offered only once this one is reached.
  def next_up
    return unless reached?
    ShopItem.available.where("price > ?", price).where.not(id: item.id).cheapest_first.first
  end
end
