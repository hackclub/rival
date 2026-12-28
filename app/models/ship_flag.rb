# Something a reviewer should know about a ship, never shown to its maker: a
# warning, or a red flag ("danger") that holds the ship until an admin says why
# it's fine. After hackclub/wrong-tool. Flags say what's true now, so one that
# stops being true goes; who dismissed what stays in the ship's review history.
class ShipFlag < ApplicationRecord
  SEVERITIES = %w[ warn danger ].freeze
  DISMISS_REASON_MIN = 10
  # Hackatime trust level => [ severity, title ]. Blue and green raise nothing.
  TRUST = {
    "red" => [ "danger", "Hackatime doesn't trust their hours (red)" ],
    "yellow" => [ "warn", "Hackatime has doubts about their hours (yellow)" ]
  }.freeze

  belongs_to :ship
  belongs_to :dismissed_by, class_name: "User", optional: true

  validates :severity, inclusion: { in: SEVERITIES }
  validates :title, presence: true

  scope :open, -> { where(dismissed_at: nil) }
  scope :danger, -> { where(severity: "danger") }
  scope :by_severity, -> { order(Arel.sql("CASE severity WHEN 'danger' THEN 0 ELSE 1 END"), :id) }

  def danger? = severity == "danger"
  def dismissed? = dismissed_at.present?
  def dismissable_by?(user) = !dismissed? && ship.reviewable_by?(user) && (!danger? || user.admin?)

  # Raises a red flag if the Fraud Squad rejected a ship we'd already approved,
  # or takes it down if they went back on that. Whether anything changed.
  def self.sync_late_rejection!(ship, rejected)
    flag = find_or_initialize_by(ship:, kind: "late_fraud_rejection")
    return false if flag.persisted? == rejected

    rejected ? flag.update!(severity: "danger", title: "The Fraud Squad rejected it after it was approved and paid") : flag.destroy!
    true
  end

  # Raises, updates or takes down the ship's trust flag to match `level`. A
  # warning that was dismissed is raised again if it turns into a red flag.
  def self.sync_trust!(ship, level)
    flag = find_or_initialize_by(ship:, kind: "hackatime_trust")
    severity, title = TRUST[level]
    return flag.persisted? && flag.destroy! unless severity

    if severity == "danger" && !flag.danger?
      flag.assign_attributes(dismissed_by: nil, dismissed_at: nil, dismiss_reason: nil)
    end
    flag.update!(severity:, title:)
  end
end
