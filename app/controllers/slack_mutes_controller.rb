# Someone turning Mr. P's @mentions in #rival off or on (User#slack_muted),
# from the small line under the prizes on Standings. Muted, their own
# shoutouts don't go out, the podium calls them an anonymous builder, and he
# doesn't DM them when their ship is approved.
class SlackMutesController < DashboardController
  def update
    muted = ActiveModel::Type::Boolean.new.cast(params[:muted])
    current_user.update!(slack_muted: muted)
    redirect_to standings_path(anchor: "slack-mentions"),
      notice: muted ? "Done. Mr. P won't mention or message you in Slack." : "Mr. P will cheer you on in Slack again."
  end
end
