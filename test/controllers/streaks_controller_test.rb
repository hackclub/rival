require "test_helper"

class StreaksControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as }

  test "the setup action follows the user's Hackatime connection" do
    project = projects(:knight_rider)
    get streak_path
    assert_select ".streak-setup[href='#{new_hackatime_link_path(project: project.id)}'][data-turbo=false]"

    user = users(:fiona)
    link_hackatime!(user)
    user.update!(activity_synced_at: Time.current)
    get streak_path
    assert_select ".streak-setup[href='#{projects_path(project: project.id)}'][data-turbo-frame=_top]"
  end

  test "today's coding updates the week and sidebar together" do
    user = users(:fiona)
    link_hackatime!(user)
    user.update!(activity_synced_at: Time.current)
    projects(:knight_rider).update_columns(hackatime_projects: [ "knight" ])
    today = DailyActivity.create!(user:, day: user.today, hackatime_seconds: { "knight" => 600 }, fetched_at: Time.current)

    get streak_path
    assert_select ".streak-setup", count: 0
    assert_select ".streak-strip__headline", "5 min left today"
    assert_select ".streak-week .streak-day", count: 7
    assert_select ".streak-week .streak-day--today[aria-current=date]"

    today.update!(hackatime_seconds: { "knight" => Streak::COUNTED_SECONDS })
    get streak_path
    assert_select ".streak-week .streak-day--done[aria-current=date]"
    assert_select ".streak-strip__number", "1"
    assert_select "turbo-stream[action=replace][target=streak_link] #streak_link", "1"
  end

  test "the strip, standings and goal pages render" do
    user = users(:fiona)
    projects(:knight_rider).update_columns(hackatime_projects: [ "knight" ])
    DailyActivity.create!(user:, day: user.today - 1, hackatime_seconds: { "knight" => 1800 }, fetched_at: Time.current)
    item = ShopItem.create!(name: "Stickers", description: "Shiny.", price: 5, category: "swag")

    get streak_path
    assert_response :success
    assert_select "turbo-frame#streak .streak-strip__number", "1"

    patch goal_path, params: { shop_item_id: item.id }
    assert_equal item, user.reload.goal_shop_item
    get streak_path
    assert_select ".goal__name", "Stickers"

    get standings_path
    assert_response :success
    assert_select ".standings-table__you", 1
    get standings_path(view: "all-time")
    assert_response :success

    delete goal_path
    assert_nil user.reload.goal_shop_item
  end

  test "time zone is set once" do
    patch time_zone_path, params: { time_zone: "Asia/Kolkata" }
    patch time_zone_path, params: { time_zone: "Europe/London" }
    assert_equal "Asia/Kolkata", users(:fiona).reload.time_zone
  end

  test "locking in a week from the card under the streak" do
    projects(:knight_rider).update_columns(hackatime_projects: [ "knight" ])
    get streak_path
    assert_select ".lock-in form[action='#{lock_in_path}'][data-turbo-frame=_top]" do
      assert_select "select[name=project_id] option", text: "Knight Rider"
      assert_select "input[type=radio][name=target_hours]", count: LockIn::TIERS.size
    end

    assert_difference -> { LockIn.count } do
      post lock_in_path, params: { project_id: projects(:knight_rider).id, target_hours: 30 }
    end
    assert_redirected_to projects_path(anchor: "streak")

    get streak_path
    assert_select ".lock-in form", count: 0
    assert_select ".lock-in .goal__name", "30 hours on Knight Rider"

    assert_select ".lock-in .goal__kicker", /\+15 pawns once your ship is approved/
    assert_select ".lock-in .goal__line", /not shipped yet/

    post lock_in_path, params: { project_id: projects(:knight_rider).id, target_hours: 20 }
    assert_match "already locked in", flash[:alert]
  end

  test "an earlier week waiting for its review is shown, and its shipped project isn't offered again" do
    projects(:knight_rider).update_columns(hackatime_projects: [ "knight" ])
    monday = Standings.current_week_start - 7
    LockIn.new(user: users(:fiona), project: projects(:knight_rider), target_hours: 20, bonus_pawns: 8, week_start: monday, locked_on: monday,
               created_at: monday.in_time_zone("UTC"), seconds: 21 * 3600).save!(validate: false)
    Ship.create!(user: users(:fiona), project: projects(:knight_rider), name: "Knight Rider", description: "B", repo_url: "https://github.com/a/b",
                 demo_url: "https://x.com", created_at: monday.in_time_zone("UTC") + 1.day)
    get streak_path
    assert_select ".lock-in__waiting", /\+8 pawns on the way for your 20 hours on Knight Rider/
    assert_select ".lock-in form", count: 0
  end
end
