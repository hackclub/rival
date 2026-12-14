require "test_helper"

class Admin::StatsControllerTest < ActionDispatch::IntegrationTest
  START = Program::DATES.begin

  test "only admins see Rival in numbers" do
    get admin_stats_path
    assert_redirected_to login_path

    sign_in_as sub: users(:fiona).hca_id
    get admin_stats_path
    assert_response :not_found
  end

  test "admins see Rival in numbers, exactly, with nobody named" do
    sign_in_as sub: users(:boss).hca_id
    travel_to START + 2 do
      get admin_stats_path
    end

    assert_response :success
    assert_select "h1", "Rival in numbers."
    assert_select ".stats__tile", text: /Builders\s*2/
    assert_select ".stats__bars th", "Linked Hackatime"
    assert_select ".stats__column", Program::DATES.count * 2, "hours per day, and who's coding per day"
    assert_select ".stats__table-view table", minimum: 2
    assert_no_match(/Hackworth|example\.com/, response.body)
  end

  test "who's coding each day, with the rest of Rival projected either way new builders come" do
    sign_in_as sub: users(:boss).hca_id
    4.times do |index|
      user = User.create!(hca_id: "ident!daily#{index}", first_name: "Daily#{index}")
      (0..index).each { |ago| DailyActivity.create!(user:, day: START + 3 - ago, seconds: 600, fetched_at: Time.current) }
    end

    travel_to START + 4 do
      get admin_stats_path

      assert_select ".stats__tile", text: /Coded yesterday.*4/m
      assert_select ".stats__legend li", text: "Current"
      assert_select ".stats__legend li", text: "New"
      assert_select ".stats__legend li", { text: "Resurrected", count: 0 }, "nobody's been away a month"
      assert_select ".stats__lines", 3
      assert_select ".stats__toggle-option--active", "Word of mouth"
      assert_select ".stats__levers tbody tr", minimum: 1

      get admin_stats_path(signups: "flat")
      assert_select ".stats__toggle-option--active", "Flat"

      get admin_stats_path(signups: "<script>")
      assert_select ".stats__toggle-option--active", "Word of mouth", "anything else is the default"
    end
  end
end
