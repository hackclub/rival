# Someone who has signed in with Hack Club Auth. Created on first sign in and
# refreshed from the ID token claims on every sign in after that.
class User < ApplicationRecord
  # admin: everything, including promoting people. reviewer: reviews ships
  # (never their own), and sees nothing else in admin.
  ROLES = %w[ admin reviewer ].freeze

  # ID token claim => column.
  CLAIM_ATTRIBUTES = {
    "email" => :email,
    "email_verified" => :email_verified,
    "given_name" => :first_name,
    "family_name" => :last_name,
    "nickname" => :nickname,
    "slack_id" => :slack_id,
    "verification_status" => :verification_status,
    "ysws_eligible" => :ysws_eligible
  }.freeze

  has_many :projects, dependent: :destroy
  has_many :ships, dependent: :destroy
  has_many :pawn_transactions, dependent: :destroy
  has_many :orders, dependent: :destroy
  has_many :daily_activities, dependent: :delete_all
  has_many :lock_ins, dependent: :delete_all
  has_many :standings_awards, dependent: :destroy
  has_many :shoutouts, dependent: :delete_all
  # The prize they're saving for (see Goal).
  belongs_to :goal_shop_item, class_name: "ShopItem", optional: true
  belongs_to :banned_by, class_name: "User", optional: true

  # Linking Hackatime gives us their Hackatime ID and a token that can read
  # their projects and hours.
  encrypts :hackatime_access_token

  # Where to post their prizes: the address claim from Hack Club Auth, kept as
  # a Hash of ADDRESS_FIELDS (strings, blanks dropped). Encrypted at rest.
  ADDRESS_FIELDS = %w[ street_address locality region postal_code country ].freeze
  serialize :address, coder: JSON
  encrypts :address

  # Also for shipping: their phone number and birthday, encrypted at rest.
  # The birthday is kept as YYYY-MM-DD text (see birthday).
  encrypts :phone_number, :birthdate
  PHONE_MAX = 32

  validates :hca_id, presence: true, uniqueness: true
  validate :granted_roles_are_known
  validate :time_zone_is_known
  validates :hackatime_uid, uniqueness: { message: "is already linked to someone else here" }, allow_nil: true

  # Everyone shows up in the standings, except accounts Hackatime flags red and
  # people we've banned.
  scope :rankable, -> { where(banned_at: nil).where("hackatime_trust_level IS DISTINCT FROM 'red'") }
  def rankable? = !banned? && hackatime_trust_level != "red"

  BAN_REASON_MAX_LENGTH = 200
  BANNED_ORDER_NOTE = "Your account is banned."
  class NotBannable < StandardError; end

  def banned? = banned_at.present?

  # Shuts someone out of Rival (DashboardController), says why for other admins,
  # and turns down their waiting orders. Nothing they own is deleted or taken
  # away, and their ships and lock-ins wait, so unban! puts it all back.
  def ban!(admin, reason:)
    reason = reason.to_s.squish
    raise NotBannable, "Only admins can ban people." unless admin.admin?
    raise NotBannable, "Say why, in #{BAN_REASON_MAX_LENGTH} characters at most." unless reason.length.between?(1, BAN_REASON_MAX_LENGTH)

    with_lock do
      raise NotBannable, "Admins can't be banned." if admin?
      raise NotBannable, "They're already banned." if banned?

      update!(banned_at: Time.current, ban_reason: reason, banned_by: admin)
    end
    # Ordering checks for a ban with their row locked, so no more can come in.
    orders.pending.find_each do |order|
      order.reject!(admin, note: BANNED_ORDER_NOTE)
    rescue Order::Closed
      next # decided or cancelled just now
    end
  end

  def unban! = update!(banned_at: nil, ban_reason: nil, banned_by: nil)

  # Hack Club Auth has ruled them out of YSWS programs (usually because they're
  # over 18): verification said "ineligible", or they're verified but not
  # eligible. Not yet verified isn't ineligible: nothing's known. As of their
  # last sign in. (The same rule as hackclub/forge.)
  def ysws_ineligible?
    verification_status == "ineligible" || (verification_status == "verified" && !ysws_eligible)
  end

  # The only identity PostHog ever sees: the id, never a name or email.
  def posthog_distinct_id = id.to_s
  scope :admins, -> { where("granted_roles @> ARRAY[?]::varchar[]", "admin") }

  # Finds or creates the user for verified ID token claims and records the
  # sign in. Only claims that were sent overwrite stored values, so a
  # narrower scope later never blanks out what we already have.
  def self.sign_in_from_claims!(claims)
    attempts = 0
    begin
      user = find_or_initialize_by(hca_id: claims.fetch("sub"))
      user.assign_attributes(claims.slice(*CLAIM_ATTRIBUTES.keys).compact.transform_keys(CLAIM_ATTRIBUTES))
      user.address = address_from(claims["address"]) || user.address
      user.phone_number = phone_from(claims["phone_number"]) || user.phone_number
      user.birthdate = birthdate_from(claims["birthdate"]) || user.birthdate
      user.granted_roles |= [ "admin" ] if bootstrap_admin?(user.hca_id)
      user.last_signed_in_at = Time.current
      user.save!
      user
    rescue ActiveRecord::RecordNotUnique
      # Two first sign ins raced on the unique index; the other one won.
      retry if (attempts += 1) == 1
      raise
    end
  end

  # The address claim as we keep it: only the fields we know, as stripped
  # strings, blanks dropped. Nil if there's nothing usable, so an absent or
  # empty claim never wipes an address we already have.
  def self.address_from(claim)
    claim = JSON.parse(claim) if claim.is_a?(String)
    return unless claim.is_a?(Hash)
    claim.stringify_keys.slice(*ADDRESS_FIELDS).transform_values { |value| value.to_s.strip }.compact_blank.presence
  rescue JSON::ParserError
    nil
  end

  # The phone number claim as we keep it, or nil if it's absent or blank (so a
  # later sign in without it never wipes one we have).
  def self.phone_from(claim) = claim.to_s.strip.first(PHONE_MAX).presence

  # The birthdate claim as YYYY-MM-DD, or nil if it's missing or not a real date.
  def self.birthdate_from(claim)
    Date.iso8601(claim.to_s.strip).iso8601
  rescue Date::Error
    nil
  end

  # Their birthday, or nil without one.
  def birthday = birthdate.present? ? Date.iso8601(birthdate) : nil

  # Signed in with a Slack ID but not added to #rival yet (JoinSlackChannelJob).
  def needs_slack_channel? = slack_id.present? && slack_channel_joined_at.nil?

  # Their address as lines for a label, or nil without one.
  def address_lines
    return if address.blank?
    [ address["street_address"], address.values_at("locality", "region", "postal_code").compact_blank.join(" "), address["country"] ].compact_blank
  end

  # ADMIN_IDS (comma-separated Hack Club IDs) promotes people on sign in, so
  # there's always a way to create the first admin.
  def self.bootstrap_admin?(hca_id)
    ENV.fetch("ADMIN_IDS", "").split(",").map(&:strip).include?(hca_id)
  end

  def name = [ first_name, last_name ].compact_blank.join(" ").presence || nickname.presence || email
  def greeting_name = first_name.presence || name

  # The name the standings show: their Slack display name (SyncSlackDisplayNameJob),
  # else their Hack Club nickname, else first name and last initial. Never a
  # full name.
  def display_name
    slack_display_name.presence || nickname.presence || [ first_name.presence || "Player", last_name.present? ? "#{last_name[0]}." : nil ].compact.join(" ")
  end

  # Their days start and end in their own time zone (from their browser, set
  # once), or UTC until we know it.
  def zone = ActiveSupport::TimeZone[time_zone.presence || "UTC"] || ActiveSupport::TimeZone["UTC"]
  def today = Time.current.in_time_zone(zone).to_date

  # The Hackatime projects picked for any of their Rival projects: only time
  # on these counts toward streaks and standings.
  def rival_hackatime_projects = projects.pluck(:hackatime_projects).flatten.uniq

  # Their streak from what's stored (ActivitySync.call also asks Hackatime).
  def streak = ActivitySync.new(self).recompute
  def streak_piece = Streak.piece_for(streak_days)

  def onboarding_finished? = onboarding_finished_at.present?

  def hackatime_linked? = hackatime_uid.present? && hackatime_access_token.present?

  # When Hackatime stops accepting their token (revoked there), so they can
  # link again. Their projects keep the Hackatime project names they picked,
  # and we keep the last trust level: revoking us doesn't clear a red one.
  def unlink_hackatime!
    Hackatime.forget(self)
    update!(hackatime_uid: nil, hackatime_access_token: nil, hackatime_linked_at: nil)
  end

  # Hackatime's trust level is a snapshot, so it's asked again once it's old.
  HACKATIME_TRUST_FRESH_FOR = 1.day
  def hackatime_trust_stale? = hackatime_trust_checked_at.nil? || hackatime_trust_checked_at < HACKATIME_TRUST_FRESH_FOR.ago
  def hackatime_untrusted? = hackatime_trust_level == "red"

  # Asks Hackatime again and keeps the answer. Raises Hackatime::Error, keeping
  # the last one, if it won't say. Only saved if they're still linked to the
  # account we asked about.
  def refresh_hackatime_trust!
    level = Hackatime.trust_level(self)
    self.class.where(id:, hackatime_uid:).update_all(hackatime_trust_level: level, hackatime_trust_checked_at: Time.current)
    reload
  end

  def role?(role) = granted_roles.include?(role.to_s)
  def admin? = role?(:admin)
  def reviewer? = role?(:reviewer)
  # Admins can do everything a reviewer can.
  def can_review? = !banned? && (admin? || reviewer?)
  scope :reviewers, -> { where("granted_roles && ARRAY[?]::varchar[]", %w[ admin reviewer ]) }

  def grant_role!(role)
    update!(granted_roles: granted_roles | [ role.to_s ])
  end

  def revoke_role!(role)
    update!(granted_roles: granted_roles - [ role.to_s ])
  end

  private

  def time_zone_is_known
    errors.add(:time_zone, "isn't a time zone we know") if time_zone.present? && ActiveSupport::TimeZone[time_zone].nil?
  end

  def granted_roles_are_known
    unknown = granted_roles - ROLES
    errors.add(:granted_roles, "has unknown roles: #{unknown.join(", ")}") if unknown.any?
  end
end
