# Someone spending pawns on a ShopItem. It starts pending, with the pawns
# already taken; an admin approves or rejects it, or the buyer cancels it
# while it's still pending. Rejecting and cancelling give the pawns back.
# Every pawn movement goes through PawnTransaction.apply! in the same database
# transaction as the status change, so a failure leaves neither half behind.
class Order < ApplicationRecord
  STATUSES = %w[ pending approved rejected cancelled ].freeze
  MAX_PENDING = 5 # per person, so one account can't tie up the queue
  NOTE_MAX_LENGTH = 200

  # Raised when an order has already been decided (say, two admins click at once).
  class Closed < StandardError; end

  belongs_to :user
  belongs_to :shop_item, optional: true
  belongs_to :reviewer, class_name: "User", optional: true

  normalizes :note, with: ->(value) { value.squish.presence }

  validates :item_name, presence: true
  validates :price, numericality: { only_integer: true, greater_than: 0 }
  validates :status, inclusion: { in: STATUSES }
  validates :note, length: { maximum: NOTE_MAX_LENGTH }

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
  scope :pending, -> { where(status: "pending") }

  STATUSES.each do |status|
    define_method(:"#{status}?") { self.status == status }
  end

  # Places an order for `item`, taking the price from `user`. Raises
  # ActiveRecord::RecordInvalid (errors on the order) if the item isn't for
  # sale, they can't afford it, or they already have too many waiting.
  def self.place!(user:, item:)
    order = new(user:, shop_item: item, item_name: item.name, price: item.price, cost_cents: item.cost_cents)

    user.with_lock do # one order at a time per person, so the checks below hold
      order.errors.add(:base, "Your account is banned") if user.banned?
      order.errors.add(:base, "#{item.name} isn't in the shop any more") unless item.available?
      if user.pawns < item.price
        order.errors.add(:base, "You need #{item.price - user.pawns} more pawns for #{item.name}")
      end
      if user.orders.pending.count >= MAX_PENDING
        order.errors.add(:base, "You have #{MAX_PENDING} orders waiting already. Wait for one to be reviewed, or cancel one")
      end
      raise ActiveRecord::RecordInvalid, order if order.errors.any?

      order.save!
      PawnTransaction.apply!(user:, amount: -order.price, reason: "Ordered #{order.item_name}")
    end
    order
  end

  def approve!(admin)
    raise Closed, "#{user.name} is banned, so this can only be rejected." if user.banned?

    decide!("approved", admin)
  end

  def reject!(admin, note: nil)
    decide!("rejected", admin, note:, refund: "Refund for #{item_name} (rejected)")
  end

  def cancel!
    decide!("cancelled", nil, refund: "Refund for #{item_name} (cancelled)")
  end

  private

  # Moves a pending order to its final status, refunding if asked. Locks the
  # order first so only one decision can win.
  def decide!(new_status, admin, note: nil, refund: nil)
    with_lock do
      raise Closed, "This order was already #{status}." unless pending?

      update!(status: new_status, reviewer: admin, reviewed_at: Time.current, note:)
      PawnTransaction.apply!(user:, amount: price, reason: refund, admin:) if refund
    end
    self
  end
end
