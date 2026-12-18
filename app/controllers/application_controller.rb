class ApplicationController < ActionController::Base
  include Authentication

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  CAMPAIGN_PARAMS = %w[ utm_source utm_medium utm_campaign utm_content utm_term ].freeze

  before_action :remember_campaign

  private

  # Keeps the first campaign link someone arrived by (first touch), so a sign-in
  # hours later still credits the link that brought them. Only the five utm_*
  # fields are kept, each capped in length, so nothing else from a URL is stored.
  def remember_campaign
    return unless request.get? && session[:campaign].blank?

    campaign = CAMPAIGN_PARAMS.to_h { [ it, params[it] ] }
      .select { |_, value| value.is_a?(String) && value.present? }
      .transform_values { it.strip.first(100) }
    session[:campaign] = campaign if campaign.any?
  end
end
