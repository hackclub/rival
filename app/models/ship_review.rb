# One decision a reviewer made on a ship, with their note. Never edited or
# deleted: together they're the ship's review history. flag_dismissed doesn't
# decide the ship: it's why a ShipFlag was let go (Ship#dismiss_flag!).
class ShipReview < ApplicationRecord
  ACTIONS = %w[ changes_requested rejected flag_dismissed ].freeze

  belongs_to :ship
  belongs_to :reviewer, class_name: "User", optional: true # nil once they've left

  validates :action, inclusion: { in: ACTIONS }
end
