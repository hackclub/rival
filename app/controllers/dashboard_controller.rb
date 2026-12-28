# Base for the signed-in area: side nav layout, sign-in required, banned people
# turned away, and never cached since every page shows personal data.
class DashboardController < ApplicationController
  layout "dashboard"

  before_action :require_sign_in
  before_action :turn_away_banned
  before_action { response.headers["Cache-Control"] = "no-store" }

  private

  # Every signed-in page and action, admin's included, comes through here.
  def turn_away_banned
    render "auth/banned", layout: "application", formats: :html, status: :forbidden if current_user.banned?
  end
end
