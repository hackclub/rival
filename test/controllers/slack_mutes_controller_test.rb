require "test_helper"

class SlackMutesControllerTest < ActionDispatch::IntegrationTest
  test "someone on Slack can turn Mr. P's mentions off and on from Standings" do
    fiona = users(:fiona)
    fiona.update_columns(slack_id: "UFIONA")
    sign_in_as sub: fiona.hca_id

    get standings_path
    assert_select "#slack-mentions button", text: "Don't mention me"

    patch slack_mute_path, params: { muted: true }
    assert_redirected_to standings_path(anchor: "slack-mentions")
    assert fiona.reload.slack_muted?
    get standings_path
    assert_select "#slack-mentions button", text: "Turn mentions back on"

    patch slack_mute_path, params: { muted: false }
    assert_not fiona.reload.slack_muted?
  end

  test "it's hidden without Slack, and needs sign in" do
    patch slack_mute_path, params: { muted: true }
    assert_redirected_to login_path

    sign_in_as sub: users(:fiona).hca_id
    get standings_path
    assert_select "#slack-mentions", count: 0
  end
end
