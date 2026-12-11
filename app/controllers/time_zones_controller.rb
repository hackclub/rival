# The browser tells us someone's time zone, so their streak days start and
# end at their midnight. Set once: changing it later could count a day twice.
class TimeZonesController < DashboardController
  def update
    zone = params.require(:time_zone).to_s
    if current_user.time_zone.blank? && ActiveSupport::TimeZone[zone]
      current_user.update!(time_zone: zone)
      current_user.daily_activities.unpaid.delete_all # asked again in their zone
      current_user.update_columns(activity_synced_at: nil)
    end
    head :no_content
  end
end
