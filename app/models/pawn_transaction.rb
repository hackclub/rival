# One change to someone's pawns, and why. Pawns are the shop's currency (one
# per hour coded). Never edited or deleted: the user's balance is the sum of
# these, kept on users.pawns so it needs no query to show.
class PawnTransaction < ApplicationRecord
  MAX_ADJUSTMENT = 100_000
  REASON_MAX_LENGTH = 200

  belongs_to :user
  belongs_to :admin, class_name: "User", optional: true
  belongs_to :ship, optional: true # the approved ship it pays for; one each

  normalizes :reason, with: ->(value) { value.squish }

  validates :amount, numericality: { only_integer: true, other_than: 0,
                                     greater_than_or_equal_to: -MAX_ADJUSTMENT, less_than_or_equal_to: MAX_ADJUSTMENT }
  validates :reason, presence: true, length: { maximum: REASON_MAX_LENGTH }

  # Changes the user's pawns by `amount`, recording it. The user's row is
  # locked, so two changes at once can't both read the old balance. Raises
  # ActiveRecord::RecordInvalid (with the errors on the transaction) if it's
  # invalid or would take them below zero.
  def self.apply!(user:, amount:, reason:, admin: nil, ship: nil)
    transaction = new(user:, amount:, reason:, admin:, ship:)
    transaction.validate!

    user.with_lock do
      balance = user.pawns + transaction.amount
      if balance.negative?
        transaction.errors.add(:amount, "would leave them with #{balance} pawns. They only have #{user.pawns}")
        raise ActiveRecord::RecordInvalid, transaction
      end

      transaction.balance_after = balance
      transaction.save!
      user.update_columns(pawns: balance, updated_at: Time.current)
    end
    transaction
  end
end
