# One decision a reviewer made on a ship, with their note. Never edited or
# deleted: together they're the ship's review history.
class ShipReview < ApplicationRecord
  ACTIONS = %w[ changes_requested rejected ].freeze

  belongs_to :ship
  belongs_to :reviewer, class_name: "User", optional: true # nil once they've left

  validates :action, inclusion: { in: ACTIONS }
end
