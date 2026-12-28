require "test_helper"

class OnboardingsControllerTest < ActionDispatch::IntegrationTest
  test "new people get Mr. P's tour on every signed-in page" do
    sign_in_as sub: users(:fiona).hca_id

    [ projects_path, shop_path ].each do |path|
      get path
      assert_select ".guide[data-controller=onboarding][hidden]" do
        assert_select "[data-onboarding-user-value^='#{users(:fiona).id}-'][data-onboarding-url-value='#{onboarding_path}']"
        assert_select "template[data-line=hello]", text: /Hey Fiona! I'm\s+Mr. P/
        assert_select "template[data-line=bots][data-choices='At least one|Nope, never|All the time']"
        assert_select "template[data-line=bots-1] a[href='https://en.wikipedia.org/wiki/Minimax'][rel~=noopener]"
        assert_select "img.guide__mr-p[src*='mr-p']"
      end
    end
    assert_select ".guide[data-onboarding-page-value=shop][data-onboarding-has-projects-value=true]"
  end

  test "on the tour the standings are made-up players and you, never real people; after it, real people only" do
    user = users(:fiona)
    sign_in_as sub: user.hca_id
    DailyActivity.create!(user: users(:boss), day: Standings.current_week_start, seconds: 3600, fetched_at: Time.current)
    users(:boss).update!(nickname: "Real Person")
    real = "Real Person"

    get standings_path
    assert_select ".podium__name", text: "Orpheus"
    assert_select ".standings-table__you", 1
    assert_select ".standings-table td strong", text: real, count: 0
    assert_select ".podium__name", text: real, count: 0
    get standings_path(view: "all-time")
    assert_select ".standings-table td strong", text: "Orpheus"

    user.update!(onboarding_finished_at: Time.current)
    get standings_path
    assert_select ".podium__name", text: real
    assert_select "*", text: "Orpheus", count: 0
  end

  test "Mr. P finds the prizes and the streak on the standings page" do
    sign_in_as sub: users(:fiona).hca_id
    get standings_path

    assert_select ".guide[data-onboarding-page-value=standings]"
    assert_select ".standings__main"
    assert_select ".standings-prizes"
    assert_select ".side-nav .side-nav__streak"
  end

  test "the things Mr. P points at are marked" do
    sign_in_as sub: users(:fiona).hca_id
    get projects_path

    assert_select '.project-grid [data-onboarding="new-project"]'
    assert_select '.side-nav [data-onboarding="shop"]'
    assert_select '.side-nav [data-onboarding="projects"]'
    assert_select '.side-nav [data-onboarding="standings"]'
    assert_select "dialog[aria-labelledby=new_project_title]" do
      assert_select "[data-onboarding=create]"
    end
  end

  test "Mr. P asks for the name and description, then talks them through linking Hackatime" do
    sign_in_as sub: users(:fiona).hca_id
    get projects_path
    assert_select ".guide[data-onboarding-hackatime-linked-value=false]"
    assert_select "template[data-line=form-description]"
    assert_select "template[data-line=form-create]", text: /The repo, screenshot and demo can wait/
    assert_select "template[data-line=hackatime-prompt]", text: /Hackatime/
    assert_select "template[data-line=hackatime-failed][data-choices='Try again|I\\'ll do it later']"
    assert_select "template[data-line=hackatime-later]", text: /since December 1, 2026 counts/
    %w[ hackatime-ask hackatime-linked hackatime-ready created-ship ].each { assert_select "template[data-line=#{it}]" }

    link_hackatime!(users(:fiona))
    get projects_path
    assert_select ".guide[data-onboarding-hackatime-linked-value=true]"
  end

  test "finishing or skipping marks it done once, and it never shows again" do
    sign_in_as sub: users(:fiona).hca_id

    freeze_time do
      patch onboarding_path
      assert_response :no_content
      assert_equal Time.current, users(:fiona).reload.onboarding_finished_at
    end

    travel 1.day do
      patch onboarding_path
      assert_not_equal Time.current, users(:fiona).reload.onboarding_finished_at, "only set the first time"
    end

    get projects_path
    assert_select ".guide", count: 0
  end

  test "needs sign in" do
    patch onboarding_path
    assert_redirected_to login_path
  end
end
