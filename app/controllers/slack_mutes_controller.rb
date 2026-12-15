# Someone turning Mr. P's @mentions in #rival off or on (User#slack_muted),
# from the small line under the prizes on Standings. Muted, their own
# shoutouts don't go out and the podium calls them an anonymous builder; it
# would stop any DMs too, if he ever sends them.
class SlackMutesController < DashboardController
  def update
    muted = ActiveModel::Type::Boolean.new.cast(params[:muted])
    current_user.update!(slack_muted: muted)
    redirect_to standings_path(anchor: "slack-mentions"),
      notice: muted ? "Done. Mr. P won't mention you in Slack." : "Mr. P will cheer you on in #rival again."
  end
end
