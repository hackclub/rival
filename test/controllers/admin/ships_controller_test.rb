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
    assert_match(/Say why in the note/, flash[:alert])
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

  test "opening a pending ship asks Hackatime again only once the answer is old" do
    link_hackatime!(users(:fiona))
    sign_in_as sub: @reviewer.hca_id
    stub_trust("yellow") do |calls|
      get admin_ship_path(@ship)
      assert_select "turbo-frame#ship_trust[src='#{trust_admin_ship_path(@ship)}']"
      assert_empty calls, "the page itself never waits on Hackatime"

      2.times { get trust_admin_ship_path(@ship) }
      assert_select ".trust--yellow", text: "Yellow"
      assert_equal 1, calls.size
      travel(2.days) { get trust_admin_ship_path(@ship) }
      assert_equal 2, calls.size

      @ship.reject!(@reviewer, note: "No.")
      travel(5.days) { get trust_admin_ship_path(@ship) }
      assert_equal 2, calls.size, "a decided ship isn't worth asking about"
    end
  end

  test "when Hackatime won't say, the last level stands and nobody is unlinked" do
    link_hackatime!(users(:fiona))
    users(:fiona).update_columns(hackatime_trust_level: "red")
    sign_in_as sub: @reviewer.hca_id

    { Hackatime::Error => /didn.t answer/, Hackatime::Expired => /link it again/ }.each do |error, message|
      stub_trust(error) { get trust_admin_ship_path(@ship) }
      assert_response :success
      assert_select ".trust--red"
      assert_select "strong", text: message
    end
    assert users(:fiona).reload.hackatime_linked?
    assert_nil users(:fiona).hackatime_trust_checked_at
  end

  test "only an admin gets to dismiss a red flag, and nobody sees their own" do
    users(:fiona).update_columns(hackatime_trust_level: "red", hackatime_trust_checked_at: Time.current)
    sign_in_as sub: @reviewer.hca_id
    get trust_admin_ship_path(@ship)
    assert_select ".flag--danger", text: "Red flag"
    assert_select "form", count: 0
    flag = @ship.flags.sole
    patch dismiss_flag_admin_ship_path(@ship, flag), params: { reason: "Looks fine to me." }
    assert @ship.held?

    sign_in_as sub: users(:boss).hca_id
    get trust_admin_ship_path(@ship)
    assert_select "form[action='#{dismiss_flag_admin_ship_path(@ship, flag)}'][data-turbo-frame=_top]"
    patch dismiss_flag_admin_ship_path(@ship, flag), params: { reason: "Checked their commits." }
    assert_not @ship.held?
    get trust_admin_ship_path(@ship)
    assert_select ".admin-review__note", text: /Checked their commits/

    users(:fiona).grant_role!(:reviewer)
    sign_in_as sub: users(:fiona).hca_id
    get admin_ship_path(@ship)
    assert_select "#ship_trust", count: 0
    assert_select ".flag--flag_dismissed", count: 0
    get trust_admin_ship_path(@ship)
    assert_response :not_found
  end

  test "a flag from another ship can't be dismissed through this one" do
    other = ship!(projects(:boss_bot), user: users(:fiona))
    users(:fiona).update_columns(hackatime_trust_level: "yellow")
    other.sync_flags!

    sign_in_as sub: @reviewer.hca_id
    patch dismiss_flag_admin_ship_path(@ship, other.flags.sole), params: { reason: "Looks fine to me." }
    assert_response :not_found
    assert_not other.flags.sole.dismissed?
  end

  test "a reviewer sends a ship to fraud review, and sees what came back" do
    @ship.update!(hackatime_projects: [ "a" ])
    users(:fiona).update_columns(hackatime_uid: "42", hackatime_trust_checked_at: Time.current)
    sign_in_as sub: @reviewer.hca_id
    get admin_ship_path(@ship)
    assert_select "form[action='#{send_to_fraud_admin_ship_path(@ship)}']"

    stub_telescreen { patch send_to_fraud_admin_ship_path(@ship) }
    assert_redirected_to admin_ships_path
    assert @ship.reload.fraud_review?
    get admin_ship_path(@ship)
    assert_select ".admin-review", text: /On its way to Telescreen/
    assert_select "textarea", count: 0

    @ship.update!(telescreen_project_id: "tele-1")
    project = telescreen_project(result: "pass_with_deduction", fields: { "deflateHours" => 0.5 })
    @ship.apply_fraud_review!(Telescreen.parse(project), as_of: Time.current)
    get admin_ships_path(status: "fraud_passed")
    assert_select "tbody tr", count: 1
    get admin_ship_path(@ship)
    assert_select ".admin-review", text: /took off\s+30 min, which leaves 1 h/
    assert_select "form[action='#{reject_admin_ship_path(@ship)}']"
    assert_select "form[action='#{send_to_fraud_admin_ship_path(@ship)}']", count: 0
    assert_no_match(/secret intel/, response.body)
  end

  test "makers see neither the fraud review nor its result, even as reviewers" do
    @ship.update!(status: "fraud_review", fraud_sent_at: Time.current, telescreen_project_id: "tele-1")
    @ship.apply_fraud_review!(Telescreen.parse(telescreen_project(result: "could_not_review")), as_of: Time.current)
    sign_in_as sub: users(:fiona).hca_id
    patch send_to_fraud_admin_ship_path(@ship)
    assert_response :not_found
    get projects_path
    assert_select ".project-card__badge", text: "In review"
    assert_no_match(/fraud/i, response.body)

    users(:fiona).grant_role!(:reviewer)
    get admin_ship_path(@ship)
    assert_select ".admin-subtitle", text: "Fraud review", count: 0
    assert_select ".flag--fraud_reviewed", count: 0
    assert_no_match(/couldn.t check it/, response.body)
  end

  test "a reviewer approves and pays; the maker can't, and sees what they got" do
    fiona = users(:fiona)
    fiona.update_columns(hackatime_uid: "42", hackatime_trust_checked_at: Time.current)
    @ship.update!(hackatime_seconds: 36_000, status: "fraud_passed", fraud_result: "pass", fraud_sent_at: 1.day.ago, telescreen_project_id: "tele-1")

    sign_in_as sub: fiona.hca_id
    patch approve_admin_ship_path(@ship), params: { hours: 10, note: "Pay me" }
    assert_response :not_found
    fiona.grant_role!(:reviewer)
    patch approve_admin_ship_path(@ship), params: { hours: 10, note: "Pay me" }
    assert_match(/own ship/, flash[:alert])
    assert_equal 0, fiona.reload.pawns
    fiona.revoke_role!(:reviewer)

    sign_in_as sub: @reviewer.hca_id
    get admin_ship_path(@ship)
    assert_select "form[action='#{approve_admin_ship_path(@ship)}'] input[name=hours][value='10.0'][max='10.0']"
    stub_telescreen(->(*) { [ 200, { project: telescreen_project(result: "pass") } ] }) do
      patch approve_admin_ship_path(@ship), params: { hours: "10.0", note: "Internal case for it." }
    end
    assert_redirected_to admin_ships_path
    assert_equal 10, fiona.reload.pawns
    get admin_ship_path(@ship)
    assert_select "form[action='#{approve_admin_ship_path(@ship)}']", count: 0
    assert_select "dd", text: /Not on Airtable yet/

    sign_in_as sub: fiona.hca_id
    get projects_path
    assert_select ".project-card__badge", text: "Approved"
    assert_select ".project-dialog__note", text: /Approved for 10 h! You got 10 pawns/
    assert_no_match(/Internal case/, response.body)
  end

  private

  # Answers Hackatime.trust_level with a level, or raises an error class.
  def stub_trust(answer)
    calls = []
    original = Hackatime.method(:trust_level)
    Hackatime.define_singleton_method(:trust_level) do |user|
      calls << user.id
      answer.is_a?(Class) ? raise(answer, "test") : answer
    end
    yield calls
  ensure
    Hackatime.define_singleton_method(:trust_level, original)
  end

  def ship!(project, user: project.user, **attributes)
    Ship.create!(user:, project:, name: project.name, description: "d", repo_url: project.repo_url || "https://github.com/x/y",
                 demo_url: "https://example.com", hackatime_projects: [], hackatime_seconds: 5_400, **attributes)
  end
end
