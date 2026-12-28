# Something people can get with their pawns. Admins add and edit them
# (Admin::ShopItemsController); the shop lists the available ones.
class ShopItem < ApplicationRecord
  include AcceptableImage

  CATEGORIES = %w[ hardware software grants swag other ].freeze
  NAME_MAX_LENGTH = 80
  DESCRIPTION_MAX_LENGTH = 1_000
  MAX_PRICE = 100_000

  has_many :orders, dependent: :nullify # they keep the name and price they were made with

  has_one_attached :image do |attachable|
    # Resized to fit, never cropped, like project screenshots.
    attachable.variant :card, resize_to_limit: [ 640, 640 ], format: :webp
  end

  scope :available, -> { where(available: true) }
  scope :cheapest_first, -> { order(:price, :name, :id) }

  # Price it from what it costs us when no price is given (Economy).
  before_validation { self.price = Economy.price_for(cost_cents) if price.blank? && cost_cents.to_i.positive? }

  normalizes :name, with: ->(value) { value.squish }
  normalizes :description, with: ->(value) { value.strip }

  validates :name, presence: true, length: { maximum: NAME_MAX_LENGTH }
  validates :description, presence: true, length: { maximum: DESCRIPTION_MAX_LENGTH }
  validates :price, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_PRICE }
  validate { errors.add(:cost_dollars, "must be a dollar amount over $0") if cost_cents && cost_cents <= 0 }
  validates :category, inclusion: { in: CATEGORIES, message: "must be one of #{CATEGORIES.to_sentence(last_word_connector: " or ")}" }
  validates_image :image

  def self.category_label(category) = category.to_s.humanize

  # Dollars in the form, cents in the database.
  def cost_dollars = cost_cents && cost_cents / 100.0
  def cost_dollars=(value)
    self.cost_cents = value.presence && (BigDecimal(value.to_s) * 100).round
  rescue ArgumentError
    self.cost_cents = -1 # fails validation
  end

  # What one pawn of it is worth to us, to spot prizes priced off the rule.
  def dollars_per_pawn = cost_cents && (cost_cents / 100.0 / price).round(2)
end
