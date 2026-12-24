module DashboardHelper
  # `for_user`: who sees it, given the signed-in user (nil for everyone).
  SideNavItem = Data.define(:label, :path, :icon, :for_user)

  # Side navigation in the signed-in area. `icon` is in app/assets/images.
  def side_nav_items
    [
      SideNavItem.new(label: "Projects", path: projects_path, icon: "side-nav/projects-logo.svg", for_user: nil),
      SideNavItem.new(label: "Standings", path: standings_path, icon: "side-nav/standings-logo.svg", for_user: nil),
      SideNavItem.new(label: "Shop", path: shop_path, icon: "side-nav/shop-logo.svg", for_user: nil),
      SideNavItem.new(label: "Admin", path: admin_root_path, icon: "side-nav/admin-logo.svg", for_user: :admin?.to_proc),
      # Reviewers who aren't admins reach ship review here; admins go through Admin.
      SideNavItem.new(label: "Ships", path: admin_ships_path, icon: "side-nav/admin-logo.svg",
                      for_user: ->(user) { user.reviewer? && !user.admin? })
    ].select { |item| item.for_user.nil? || (current_user && item.for_user.call(current_user)) }
  end

  # The item for this page or any page under it (e.g. Admin for /admin/users/1).
  def side_nav_current?(item)
    request.path == item.path || request.path.start_with?("#{item.path.chomp("/")}/")
  end
end
