require "test_helper"

class ProjectsControllerTest < ActionDispatch::IntegrationTest
  def valid_params(**overrides)
    { project: { name: "Snake Charmer", description: "Plays snake.", repo_url: "https://github.com/fiona/snake",
                 demo_url: "", **overrides } }
  end

  test "projects pages need sign in" do
    get projects_path
    assert_redirected_to login_path
    post projects_path, params: valid_params
    assert_redirected_to login_path
  end

  test "there's no separate project page any more" do
    assert_raises(ActionController::RoutingError) { Rails.application.routes.recognize_path("/projects/1") }
  end

  test "index shows the count, the user's own cards and a plus card" do
    sign_in_as sub: users(:fiona).hca_id
    get projects_path

    assert_response :success
    assert_select ".projects__lede", text: /You have 1 project\.\s+Want to start a new one\?/
    assert_select ".project-grid > li", count: 2
    assert_select ".project-card", text: /Boss Bot/, count: 0
    assert_select ".project-grid > li:last-child button.project-card--new[data-action='dialog#open']"
    assert_select "dialog.modal form#new_project_form[action='#{projects_path}'][enctype='multipart/form-data']" do
      assert_select "input[type=file][name='project[cover_image]'][accept='image/png,image/jpeg,image/webp']"
      assert_select "input[name='project[name]'][required]"
      assert_select "textarea[name='project[description]'][required]"
      assert_select "input[name='project[demo_url]']:not([required])"
      assert_select "input[name='project[repo_url]']:not([required])"
    end
    assert_select "button[type=submit][form=new_project_form]", text: /Create project/
    assert_select "[data-dialog-open-value=true]", count: 0
  end

  test "each card opens its own popup, filled in, with no clashing ids" do
    sign_in_as sub: users(:fiona).hca_id
    project = projects(:knight_rider)
    project.cover_image.attach(fixture_file_upload("cover.png", "image/png"))
    id = "project_#{project.id}"

    get projects_path

    assert_select "li[data-controller=dialog][data-dialog-open-value=false]" do
      assert_select "button.project-card[data-action='dialog#open']", text: /Knight Rider/
      assert_select "dialog[aria-labelledby=#{id}_title]" do
        assert_select "h2##{id}_title", text: "Knight Rider"
        assert_select "form##{id}_form[action='#{project_path(project)}'] input[name=_method][value=patch]", count: 1
        assert_select "##{id}_project_name[value='Knight Rider']"
        assert_select "##{id}_project_repo_url[value='https://github.com/fiona/knight-rider']"
        assert_select "img.cover-drop__preview[alt='Current cover'][src][loading=lazy]:not([hidden])"
        assert_select ".hackatime-slot", text: /Link Hackatime/
        assert_select "button[type=submit][form=#{id}_form]", text: "Save"
        assert_select "dialog form[action='#{project_path(project)}'] input[name=_method][value=delete]", count: 1
        assert_select "dialog button[autofocus]", text: "Keep it"
      end
    end

    ids = css_select("[id]").map { it["id"] }
    assert_equal ids.uniq, ids, "ids must be unique when every popup is on the page"
  end

  test "?project= opens that popup, but only for the user's own projects" do
    sign_in_as sub: users(:fiona).hca_id

    get projects_path(project: projects(:knight_rider).id)
    assert_select "li[data-dialog-open-value=true] dialog[aria-labelledby=project_#{projects(:knight_rider).id}_title]"

    get projects_path(project: projects(:boss_bot).id)
    assert_response :success
    assert_select "[data-dialog-open-value=true]", count: 0
  end

  # Create -----------------------------------------------------------------

  test "creating a project saves it for the user and opens it" do
    sign_in_as sub: users(:fiona).hca_id

    stub_github(:public) do
      assert_difference -> { users(:fiona).projects.count } do
        post projects_path, params: valid_params(
          repo_url: "github.com/fiona/snake.git", demo_url: "https://snake.example.com",
          cover_image: fixture_file_upload("cover.png", "image/png"))
      end
    end

    project = users(:fiona).projects.order(:id).last
    assert_redirected_to new_hackatime_link_path(project: project.id), "links Hackatime first"
    assert project.cover_image.attached?
    assert_equal "https://github.com/fiona/snake", project.repo_url
  end

  test "a project can be created without a repo, and asks for one before shipping" do
    sign_in_as sub: users(:fiona).hca_id
    users(:fiona).update!(hackatime_uid: "42", hackatime_access_token: "t")

    assert_difference -> { users(:fiona).projects.count } do
      post projects_path, params: valid_params(repo_url: "")
    end
    project = users(:fiona).projects.order(:id).last
    assert_nil project.repo_url
    assert_redirected_to projects_path(project: project.id)

    follow_redirect!
    assert_select "#project_#{project.id}_note", text: /Finish the requirements before shipping: add its GitHub repo, add a cover image/
    assert_select ".project-card__repo", count: users(:fiona).projects.where.not(repo_url: nil).count
  end

  test "creating once Hackatime is linked opens the new project" do
    sign_in_as sub: users(:fiona).hca_id
    users(:fiona).update!(hackatime_uid: "42", hackatime_access_token: "t")

    stub_github(:public) { post projects_path, params: valid_params(cover_image: fixture_file_upload("cover.png", "image/png")) }

    project = users(:fiona).projects.order(:id).last
    assert_redirected_to projects_path(project: project.id)
    follow_redirect!
    assert_select "li[data-dialog-open-value=true]" do
      assert_select "button.project-card img.project-cover"
      assert_select "dialog [role=status]", text: /Snake Charmer is ready/
      assert_select "[data-reveal-target=extra]", text: /add a demo link/
      assert_select "turbo-frame#project_#{project.id}_hackatime[loading=lazy][src='#{hackatime_projects_path(project: project.id)}']"
    end
    assert_select "form#new_project_form:not([data-turbo])"
  end

  test "without Hackatime the new-project form skips Turbo and each popup offers linking" do
    sign_in_as sub: users(:fiona).hca_id
    project = projects(:knight_rider)

    get projects_path

    assert_select "form#new_project_form[data-turbo=false]"
    assert_select "form#project_#{project.id}_form:not([data-turbo])"
    assert_select "a[href='#{new_hackatime_link_path(project: project.id)}'][data-turbo=false]", text: "Link"
  end

  test "invalid projects re-open the new-project popup with errors" do
    sign_in_as sub: users(:fiona).hca_id

    stub_github(:missing) do
      assert_no_difference -> { Project.count } do
        post projects_path, params: valid_params(name: "")
      end
    end

    assert_response :unprocessable_content
    assert_select "[data-dialog-open-value=true]", count: 1
    assert_select "[data-dialog-open-value=true] > header + .project-grid + dialog [role=alert]", text: /Fix the fields marked below/
    assert_select "#new_project_project_name[aria-invalid=true][aria-describedby=new_project_project_name_error]"
    assert_select "#new_project_project_name_error", text: "Name can't be blank"
    assert_select "#new_project_project_repo_url_error", text: /\AGitHub repo isn.t a public repository/
    assert_select "#new_project_project_repo_url[value='https://github.com/fiona/snake']"
  end

  test "people can't create projects for someone else" do
    sign_in_as sub: users(:fiona).hca_id

    stub_github(:public) { post projects_path, params: valid_params.deep_merge(project: { user_id: users(:boss).id }) }

    assert_equal users(:fiona), Project.order(:id).last.user
  end

  # Edit -------------------------------------------------------------------

  test "owners can edit their project without GitHub being asked again" do
    sign_in_as sub: users(:fiona).hca_id
    project = projects(:knight_rider)

    stub_github(:missing) do |requested|
      patch project_path(project), params: { project: { name: "Knight Rider II", description: "Now with bishops." } }
      assert_empty requested
    end

    assert_redirected_to projects_path(project: project.id)
    assert_equal [ "Knight Rider II", "Now with bishops." ], project.reload.values_at(:name, :description)
    follow_redirect!
    assert_select "li[data-dialog-open-value=true] dialog [role=status]", text: "Saved."
  end

  test "changing the repo checks it again" do
    sign_in_as sub: users(:fiona).hca_id
    project = projects(:knight_rider)

    stub_github(:missing) { patch project_path(project), params: { project: { repo_url: "github.com/fiona/gone" } } }

    assert_response :unprocessable_content
    assert_equal "https://github.com/fiona/knight-rider", project.reload.repo_url
    assert_select "li[data-dialog-open-value=true]"
    assert_select "#project_#{project.id}_project_repo_url_error", text: /isn.t a public repository/
  end

  test "a failed edit keeps showing the saved project on the card and title" do
    sign_in_as sub: users(:fiona).hca_id
    project = projects(:knight_rider)
    id = "project_#{project.id}"

    patch project_path(project), params: { project: { name: "" } }

    assert_response :unprocessable_content
    assert_select ".project-card__name", text: "Knight Rider"
    assert_select "##{id}_title", text: "Knight Rider"
    assert_select "##{id}_project_name[aria-invalid=true]"
    assert_select "##{id}_project_name_error", text: "Name can't be blank"
    assert_select "[data-dialog-open-value=true]", count: 1
    assert_equal "Knight Rider", project.reload.name
  end

  test "adding or replacing the cover image" do
    sign_in_as sub: users(:fiona).hca_id
    project = projects(:knight_rider)

    patch project_path(project), params: { project: { cover_image: fixture_file_upload("cover.png", "image/png") } }
    assert project.reload.cover_image.attached?
    first_blob = project.cover_image.blob

    patch project_path(project), params: { project: { cover_image: fixture_file_upload("cover.webp", "image/webp") } }
    assert_equal "image/webp", project.reload.cover_image.blob.content_type
    assert_not_equal first_blob, project.cover_image.blob
  end

  test "a bad cover image is rejected and the old one kept" do
    sign_in_as sub: users(:fiona).hca_id
    project = projects(:knight_rider)
    project.cover_image.attach(fixture_file_upload("cover.png", "image/png"))
    blob = project.cover_image.blob

    patch project_path(project), params: { project: { cover_image: fixture_file_upload("not-an-image.png", "image/png") } }

    assert_response :unprocessable_content
    assert_equal blob, project.reload.cover_image.blob
    assert_select "#project_#{project.id}_cover_error", text: /must be a PNG, JPEG or WEBP/
  end

  test "editing can't move a project to someone else" do
    sign_in_as sub: users(:fiona).hca_id
    project = projects(:knight_rider)

    patch project_path(project), params: { project: { name: "Mine", user_id: users(:boss).id } }

    assert_equal users(:fiona), project.reload.user
  end

  # Delete -----------------------------------------------------------------

  test "owners can delete their project" do
    sign_in_as sub: users(:fiona).hca_id
    project = projects(:knight_rider)

    assert_difference -> { Project.count }, -1 do
      delete project_path(project)
    end
    assert_redirected_to projects_path
    assert_response :see_other
    follow_redirect!
    assert_select "[role=status]", text: "Knight Rider was deleted."
    assert_select ".projects__lede", text: /You have 0 projects/
  end

  test "deleting a project removes its cover image too" do
    sign_in_as sub: users(:fiona).hca_id
    project = projects(:knight_rider)
    project.cover_image.attach(fixture_file_upload("cover.png", "image/png"))

    assert_enqueued_with(job: ActiveStorage::PurgeJob) { delete project_path(project) }
  end

  test "nobody can edit, delete or ship someone else's project" do
    sign_in_as sub: users(:fiona).hca_id
    project = projects(:boss_bot)

    patch project_path(project), params: { project: { name: "Pwned" } }
    assert_response :not_found
    patch ship_project_path(project), params: { project: { name: "Pwned" } }
    assert_response :not_found
    delete project_path(project)
    assert_response :not_found

    assert_equal "Boss Bot", project.reload.name
  end

  test "editing, deleting and shipping need sign in" do
    patch project_path(projects(:knight_rider)), params: { project: { name: "x" } }
    assert_redirected_to login_path
    patch ship_project_path(projects(:knight_rider)), params: { project: { name: "x" } }
    assert_redirected_to login_path
    delete project_path(projects(:knight_rider))
    assert_redirected_to login_path
    assert_equal "Knight Rider", projects(:knight_rider).reload.name
  end

  # Ready to ship? ---------------------------------------------------------

  test "Ship! is enabled and swaps the note for what's missing" do
    sign_in_as sub: users(:fiona).hca_id
    id = "project_#{projects(:knight_rider).id}"

    get projects_path

    assert_select ".ship-check", count: 0
    assert_select "button:not([disabled])[data-action='reveal#show']", text: /Ship!/
    assert_select "##{id}_note [data-reveal-target=default]", text: /Shipping sends it for review/
    assert_select "##{id}_note [data-reveal-target=extra][hidden]", text: /Finish the requirements before shipping: add a cover image and link Hackatime and pick its projects\./
    assert_select "dialog[aria-labelledby=ship_#{id}_title]", count: 0
  end

  test "the new-project popup has no ship parts" do
    sign_in_as sub: users(:fiona).hca_id
    get projects_path
    assert_select "dialog[aria-labelledby=new_project_title] [data-reveal-target]", count: 0
  end

  test "a project with everything done can be shipped after confirming" do
    sign_in_as sub: users(:fiona).hca_id
    project = ready_project
    id = "project_#{project.id}"

    get projects_path
    assert_select "[data-reveal-target=extra]", count: 0
    assert_select "button:not([disabled])[data-action='dialog#open']", text: /Ship!/
    assert_select "dialog[aria-labelledby=ship_#{id}_title]" do
      assert_select "button[autofocus]", text: "Not yet"
      assert_select "button[type=submit][form=#{id}_form][formaction='#{ship_project_path(project)}']", text: /Ship it/
    end

    stub_hackatime_projects([ [ "knight-rider", 7_200 ], [ "knight-rider-web", 1_800 ], [ "other", 60 ] ]) do |calls|
      assert_difference -> { Ship.count } do
        patch ship_project_path(project), params: { project: { name: "Knight Rider" } }
      end
      assert_includes calls, true, "asks Hackatime afresh for the time"
    end

    ship = Ship.last
    assert_equal [ users(:fiona), project, "pending" ], [ ship.user, ship.project, ship.status ]
    assert_equal [ "Knight Rider", project.description, project.repo_url, project.demo_url ],
                 ship.values_at(:name, :description, :repo_url, :demo_url)
    assert_equal [ %w[ knight-rider knight-rider-web ], 9_000 ], ship.values_at(:hackatime_projects, :hackatime_seconds)

    assert_redirected_to projects_path(project: project.id)
    follow_redirect!
    assert_select "dialog [role=status]", text: "Shipped! Knight Rider is in review."
    assert_select ".project-card__badge", text: "In review"
    assert_select "button[disabled]", text: "In review"
    assert_select "dialog[aria-labelledby=ship_#{id}_title]", count: 0
  end

  test "a project can't be shipped twice while it's in review" do
    sign_in_as sub: users(:fiona).hca_id
    project = ready_project

    stub_hackatime_projects([ [ "knight-rider", 7_200 ], [ "knight-rider-web", 1_800 ] ]) do
      patch ship_project_path(project), params: { project: { name: "Knight Rider" } }
      assert_no_difference -> { Ship.count } do
        patch ship_project_path(project), params: { project: { name: "Knight Rider" } }
      end
    end
    assert_equal "Knight Rider is already in review.", flash[:alert]
  end

  test "shipping refuses projects Hackatime no longer lists, and when Hackatime is down" do
    sign_in_as sub: users(:fiona).hca_id
    project = ready_project

    stub_hackatime_projects([ [ "knight-rider", 7_200 ] ]) do
      patch ship_project_path(project), params: { project: { name: "Knight Rider" } }
    end
    assert_match(/knight-rider-web isn't on Hackatime as a project started since December 1, 2026 any more/, flash[:alert])

    stub_hackatime_projects(:down) { patch ship_project_path(project), params: { project: { name: "Knight Rider" } } }
    assert_match(/Hackatime didn't answer, so nothing was shipped/, flash[:alert])

    stub_hackatime_projects(:expired) { patch ship_project_path(project), params: { project: { name: "Knight Rider" } } }
    assert_match(/Hackatime stopped accepting your link/, flash[:alert])
    assert_not users(:fiona).reload.hackatime_linked?, "a revoked link is cleared so they can link again"

    assert_equal 0, Ship.count
  end

  test "shipping saves the form's changes first" do
    sign_in_as sub: users(:fiona).hca_id
    project = projects(:knight_rider)

    patch ship_project_path(project), params: { project: { description: "Shipped with bishops." } }

    assert_equal "Shipped with bishops.", project.reload.description
  end

  test "shipping with invalid changes saves nothing and shows the errors" do
    sign_in_as sub: users(:fiona).hca_id
    project = ready_project

    patch ship_project_path(project), params: { project: { name: "" } }

    assert_response :unprocessable_content
    assert_select "#project_#{project.id}_project_name_error", text: "Name can't be blank"
    assert_equal "Knight Rider", project.reload.name
    assert_equal 0, Ship.count
  end

  test "the server refuses to ship an unfinished project, whatever the page says" do
    sign_in_as sub: users(:fiona).hca_id

    patch ship_project_path(projects(:knight_rider)), params: { project: { name: "Knight Rider" } }

    assert_redirected_to projects_path(project: projects(:knight_rider).id)
    follow_redirect!
    assert_select "dialog [role=alert]", text: /Finish the requirements/
  end

  # Picking Hackatime projects ------------------------------------------------

  test "picking Hackatime projects saves them, and unticking all clears them" do
    sign_in_as sub: users(:fiona).hca_id
    link_hackatime!(users(:fiona))
    project = projects(:knight_rider)

    stub_hackatime_projects([ [ "knight-rider", 7_200 ], [ "other", 60 ] ]) do
      patch project_path(project), params: { project: { hackatime_projects: [ "", "knight-rider" ] } }
    end
    assert_equal [ "knight-rider" ], project.reload.hackatime_projects

    stub_hackatime_projects(:down) do |calls|
      patch project_path(project), params: { project: { hackatime_projects: [ "" ] } }
      assert_empty calls, "removing needs no check"
    end
    assert_equal [], project.reload.hackatime_projects
  end

  test "you can't pick a Hackatime project you didn't start since the start date" do
    sign_in_as sub: users(:fiona).hca_id
    link_hackatime!(users(:fiona))
    project = projects(:knight_rider)

    stub_hackatime_projects([ [ "knight-rider", 7_200 ] ]) do
      patch project_path(project), params: { project: { hackatime_projects: [ "", "old-thing" ] } }
    end

    assert_response :unprocessable_content
    assert_select "dialog [role=alert]", text: /old-thing isn't a Hackatime project you started since December 1, 2026/
    assert_select "turbo-frame#project_#{project.id}_hackatime[src*='selected']"
    assert_equal [], project.reload.hackatime_projects
  end

  test "a Hackatime project counts for only one of your projects" do
    sign_in_as sub: users(:fiona).hca_id
    link_hackatime!(users(:fiona))
    other = users(:fiona).projects.new(name: "Other", description: "x", repo_url: "https://github.com/fiona/other", hackatime_projects: [ "knight-rider" ])
    other.save!(validate: false)

    stub_hackatime_projects([ [ "knight-rider", 7_200 ] ]) do
      patch project_path(projects(:knight_rider)), params: { project: { hackatime_projects: [ "knight-rider" ] } }
    end

    assert_response :unprocessable_content
    assert_select "dialog [role=alert]", text: /knight-rider already counts for another of your projects/
  end

  private

  # Knight Rider with a cover, a demo link, and Hackatime projects picked.
  def ready_project
    link_hackatime!(users(:fiona))
    projects(:knight_rider).tap do |project|
      project.cover_image.attach(fixture_file_upload("cover.png", "image/png"))
      project.update_columns(hackatime_projects: %w[ knight-rider knight-rider-web ])
    end
  end
end
