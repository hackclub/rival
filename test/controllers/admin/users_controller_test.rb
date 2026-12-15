require "test_helper"

class Admin::UsersControllerTest < ActionDispatch::IntegrationTest
  test "admin pages need sign in" do
    admin_pages.each do |path|
      get path
      assert_redirected_to login_path, path
    end
  end

  test "admin pages are hidden from non-admins, and so is the nav link" do
    sign_in_as sub: users(:fiona).hca_id

    admin_pages.each do |path|
      get path
      assert_response :not_found, path
    end
    post promote_admin_user_path(users(:fiona))
    assert_response :not_found
    assert_not users(:fiona).reload.admin?

    get projects_path
    assert_select "a[href='#{admin_root_path}']", count: 0
  end

  test "admin home links to users and highlights Admin in the nav" do
    sign_in_as sub: users(:boss).hca_id

    get admin_root_path
    assert_response :success
    assert_select "a.admin-link[href='#{admin_users_path}']", text: /Users/
    assert_select "a.admin-link[href='#{admin_stats_path}']", text: /Stats/
    assert_select "a.side-nav__link[aria-current=page][href='#{admin_root_path}']", text: /Admin/
  end

  test "users index lists everyone in ID order" do
    sign_in_as sub: users(:boss).hca_id

    get admin_users_path
    assert_response :success
    assert_select "a.side-nav__link[aria-current=page]", text: /Admin/
    assert_select ".admin-table tbody tr", count: User.count
    assert_select ".admin-table a[href='#{admin_user_path(users(:fiona))}']", text: "Fiona Hackworth"
    assert_select ".admin-table td", text: "fiona@example.com"
    assert_select ".admin-table .role-pill--admin", count: 1
    assert_equal User.order(:id).pluck(:id).map(&:to_s), css_select(".admin-table__id").map(&:text)
  end

  test "users index paginates" do
    sign_in_as sub: users(:boss).hca_id
    stub_const(Admin::UsersController, :PER_PAGE, 1) do
      get admin_users_path
      assert_select ".admin-table tbody tr", count: 1
      assert_select "a[rel=next][href='#{admin_users_path(page: 2)}']"

      get admin_users_path(page: User.count)
      assert_select "a[rel=next]", count: 0
      assert_select "a[rel=prev]"
    end
  end

  test "user page shows everything and a promote button" do
    sign_in_as sub: users(:boss).hca_id

    get admin_user_path(users(:fiona))
    assert_response :success
    assert_select "h1", text: "Fiona Hackworth."
    { "Hack Club ID" => "ident!fiona", "Email" => "fiona@example.com", "Last name" => "Hackworth" }.each do |label, value|
      assert_select ".admin-details__row", text: /#{label}\s*#{Regexp.escape(value)}/
    end
    assert_select "form[action='#{promote_admin_user_path(users(:fiona))}'] button[data-turbo-confirm]", text: /Promote to admin/
  end

  test "user page shows their address, escaped, or a dash" do
    sign_in_as sub: users(:boss).hca_id

    get admin_user_path(users(:fiona))
    assert_select ".admin-details__row", text: /Address\s*—/

    users(:fiona).update!(address: { "street_address" => "1 <b>Main</b> St", "locality" => "Town", "country" => "US" })
    get admin_user_path(users(:fiona))
    assert_select "address.admin-address", text: /1 <b>Main<\/b> St\s*Town\s*US/
    assert_select "address b", count: 0
  end

  test "promoting makes the user an admin" do
    sign_in_as sub: users(:boss).hca_id

    post promote_admin_user_path(users(:fiona))
    assert_redirected_to admin_user_path(users(:fiona))
    assert users(:fiona).reload.admin?

    follow_redirect!
    assert_select "[role=status]", text: /now an admin/
    assert_select "form[action='#{promote_admin_user_path(users(:fiona))}']", count: 0
  end

  test "muting someone keeps them out of #rival, and only admins can" do
    fiona = users(:fiona)
    sign_in_as sub: fiona.hca_id
    patch mute_shoutouts_admin_user_path(fiona), params: { muted: true }
    assert_response :not_found
    assert_not fiona.reload.slack_muted?

    sign_in_as sub: users(:boss).hca_id
    get admin_user_path(fiona)
    assert_select "button", text: "Mute"

    patch mute_shoutouts_admin_user_path(fiona), params: { muted: true }
    assert_redirected_to admin_user_path(fiona)
    assert fiona.reload.slack_muted?

    patch mute_shoutouts_admin_user_path(fiona), params: { muted: false }
    assert_not fiona.reload.slack_muted?
  end

  test "the shoutouts page lists what's waiting and what went out" do
    fiona = users(:fiona)
    Shoutout.create!(kind: "lock_in", key: "1", user: fiona, post_after: Time.current)
    Shoutout.create!(kind: "podium", key: "2026-12-07", post_after: Time.current, state: "posted", posted_at: Time.current)
    sign_in_as sub: users(:boss).hca_id

    get admin_shoutouts_path
    assert_response :success
    assert_select "td", text: "Lock in"
    assert_select "td", text: /Week of December 7, 2026/
    assert_select ".flag", text: "Posted"
  end

  test "an unknown user is a 404" do
    sign_in_as sub: users(:boss).hca_id

    get admin_user_path(id: 0)
    assert_response :not_found
  end

  private

  def admin_pages = [ admin_root_path, admin_stats_path, admin_users_path, admin_user_path(users(:fiona)), admin_shoutouts_path ]

  # Defines `name` on `mod` for the block (shadowing an inherited one).
  def stub_const(mod, name, value)
    mod.const_set(name, value)
    yield
  ensure
    mod.send(:remove_const, name) if mod.const_defined?(name, false)
  end
end
