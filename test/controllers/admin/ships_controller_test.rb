require "test_helper"

class Admin::ShipsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @project = projects(:knight_rider)
    @ship = ship!(@project, created_at: 2.days.ago)
    @reviewer = User.create!(hca_id: "ident!rev", first_name: "Rae", granted_roles: [ "reviewer" ])
  end

  test "ships are hidden from anyone who isn't a reviewer or admin" do
    get admin_ships_path
    assert_redirected_to login_path

    sign_in_as sub: users(:fiona).hca_id
    get admin_ships_path
    assert_response :not_found
    get admin_ship_path(@ship)
    assert_response :not_found
    patch reject_admin_ship_path(@ship), params: { note: "nope" }
    assert_response :not_found
    assert @ship.reload.pending?
  end

  test "a reviewer can review ships but sees nothing else in admin" do
    sign_in_as sub: @reviewer.hca_id

    get admin_ships_path
    assert_response :success
    assert_select "a[href='#{admin_ship_path(@ship)}']", text: "Knight Rider"
    assert_select "a[href='#{admin_user_path(users(:fiona))}']", count: 0, msg: "user pages are admin-only, so no link"
    assert_select "a[href='#{admin_root_path}']", count: 0
    assert_select "a[href='#{admin_ships_path}']", text: /Ships/

    [ admin_root_path, admin_users_path, admin_user_path(users(:fiona)), admin_orders_path, admin_projects_path ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "pending ships first, oldest first, with tabs for the rest" do
    newer = ship!(projects(:boss_bot), user: users(:boss))
    gone = ship!(projects(:boss_bot), user: users(:boss), status: "rejected", name: "Gone Bot")
    projects(:boss_bot).ships.update_all(project_id: nil)

    sign_in_as sub: users(:boss).hca_id
    get admin_ships_path
    assert_response :success
    assert_select ".admin-muted", text: /2 ships waiting for review/
    assert_select "tbody tr", count: 2
    assert_select "tbody tr:first-child a", text: "Knight Rider"
    assert_select "tbody tr:last-child a[href='#{admin_ship_path(newer)}']"

    get admin_ships_path(status: "rejected")
    assert_select "tbody tr", count: 1
    assert_select "tbody tr a", text: gone.name

    get admin_root_path
    assert_select "a[href='#{admin_ships_path}']", text: /Ships/
  end

  test "a reviewer requests changes with a note the maker sees" do
    sign_in_as sub: @reviewer.hca_id
    get admin_ship_path(@ship)
    assert_response :success
    assert_select "form[action='#{request_changes_admin_ship_path(@ship)}'] textarea[required]"

    patch request_changes_admin_ship_path(@ship), params: { note: "Add a README, please." }
    assert_redirected_to admin_ships_path
    assert @ship.reload.changes_requested?
    assert_equal @reviewer, @ship.reviews.last.reviewer

    sign_in_as sub: users(:fiona).hca_id
    get projects_path
    assert_select ".project-card__badge", text: "Changes requested"
    assert_select ".project-dialog__review", text: /Add a README, please\./
  end

  test "a blank note is refused and nothing changes" do
    sign_in_as sub: @reviewer.hca_id
    patch reject_admin_ship_path(@ship), params: { note: "  " }
    assert_redirected_to admin_ship_path(@ship)
    follow_redirect!
    assert_match(/Say why/, flash[:alert])
    assert @ship.reload.pending?
  end

  test "nobody reviews their own ship, even an admin posting directly" do
    own = ship!(projects(:boss_bot), user: users(:boss))
    sign_in_as sub: users(:boss).hca_id

    get admin_ship_path(own)
    assert_select "form[action='#{reject_admin_ship_path(own)}']", count: 0
    assert_select ".admin-review", text: /your own ship/

    patch reject_admin_ship_path(own), params: { note: "self-reject" }
    assert own.reload.pending?
    assert_match(/own ship/, flash[:alert])
  end

  test "rejecting is final, and the maker is told" do
    sign_in_as sub: users(:boss).hca_id
    patch reject_admin_ship_path(@ship), params: { note: "It's a copy of someone else's bot." }
    assert @ship.reload.rejected?

    patch request_changes_admin_ship_path(@ship), params: { note: "wait" }
    assert_match(/already rejected/, flash[:alert])

    sign_in_as sub: users(:fiona).hca_id
    get projects_path
    assert_select ".project-card__badge", text: "Not approved"
  end

  test "admins make and unmake reviewers; reviewers can't" do
    fiona = users(:fiona)
    sign_in_as sub: @reviewer.hca_id
    patch reviewer_admin_user_path(fiona), params: { reviewer: true }
    assert_response :not_found
    assert_not fiona.reload.reviewer?

    sign_in_as sub: users(:boss).hca_id
    patch reviewer_admin_user_path(fiona), params: { reviewer: true }
    assert fiona.reload.reviewer?
    patch reviewer_admin_user_path(fiona), params: { reviewer: false }
    assert_not fiona.reload.reviewer?
    assert_equal [], fiona.granted_roles
  end

  test "admins see every decision on the reviews page; reviewers can't" do
    @ship.request_changes!(@reviewer, note: "Add a README.")
    other = ship!(projects(:boss_bot), user: users(:boss))
    other.reject!(@reviewer, note: "A copy.")

    sign_in_as sub: @reviewer.hca_id
    get admin_reviews_path
    assert_response :not_found

    sign_in_as sub: users(:boss).hca_id
    get admin_reviews_path
    assert_response :success
    assert_select "tbody tr", count: 2
    assert_select "tbody tr:first-child td", text: "A copy."
    assert_select "tbody tr td", text: "Add a README."
    assert_select "a[href='#{admin_user_path(@reviewer)}']" # signing in renames them, so not asserting the name

    get admin_reviews_path(action_filter: "changes_requested")
    assert_select "tbody tr", count: 1
    get admin_reviews_path(action_filter: "bogus")
    assert_select "tbody tr", count: 2

    get admin_root_path
    assert_select "a[href='#{admin_reviews_path}']"
  end

  private

  def ship!(project, user: project.user, **attributes)
    Ship.create!(user:, project:, name: project.name, description: "d", repo_url: project.repo_url || "https://github.com/x/y",
                 demo_url: "https://example.com", hackatime_projects: [], hackatime_seconds: 5_400, **attributes)
  end
end
