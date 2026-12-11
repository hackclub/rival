require "test_helper"

class DashboardTest < ActionDispatch::IntegrationTest
  teardown { ENV.delete("ADMIN_IDS") }

  test "every dashboard page needs sign in" do
    [ projects_path, shop_path, admin_root_path ].each do |path|
      get path
      assert_redirected_to login_path, path
    end
  end

  test "sign in lands on projects, which greets the user" do
    sign_in_as given_name: "Shreyas"

    assert_redirected_to projects_path
    follow_redirect!
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_select "h1.dashboard__title", text: "Hey, Shreyas."
    assert_select ".site-header", count: 0
    assert_select "footer", count: 0
  end

  test "side nav marks the current page and has a Leave button" do
    sign_in_as

    get shop_path
    assert_response :success
    assert_select "nav.side-nav[aria-label=Main]" do
      assert_select "a.side-nav__link", count: 3
      assert_select "a[aria-current=page][href='#{shop_path}']", text: /Shop/
      assert_select "a[aria-current=page]", count: 1
      assert_select "img.side-nav__icon[alt='']", count: 3
      assert_select "form[action='#{logout_path}'] button", text: /Leave/
    end
  end

  test "the account page is gone" do
    assert_not Rails.application.routes.url_helpers.respond_to?(:account_path)
  end
end
