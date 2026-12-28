# One step in a ship's review: a reviewer's decision with their note, or news
# from the Fraud Squad (the fraud_ ones, which have no reviewer). Never edited
# or deleted: together they're the ship's review history. flag_dismissed doesn't
# decide the ship: it's why a ShipFlag was let go (Ship#dismiss_flag!).
class ShipReview < ApplicationRecord
  # From Telescreen. refused: it wouldn't take the ship. reopened: they're
  # looking again. withdrawn: taken out of their queue.
  FRAUD_ACTIONS = %w[ fraud_reviewed fraud_rejected fraud_reopened fraud_refused fraud_withdrawn ].freeze
  ACTIONS = (%w[ approved changes_requested rejected sent_to_fraud flag_dismissed ] + FRAUD_ACTIONS).freeze
  # Not for the ship's maker, even if they're a reviewer.
  STAFF_ONLY = (%w[ approved sent_to_fraud flag_dismissed ] + FRAUD_ACTIONS).freeze

  belongs_to :ship
  belongs_to :reviewer, class_name: "User", optional: true # nil once they've left

  validates :action, inclusion: { in: ACTIONS }

  def from_telescreen? = FRAUD_ACTIONS.include?(action)
end
