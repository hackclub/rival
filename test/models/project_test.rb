require "test_helper"

class ProjectTest < ActiveSupport::TestCase
  def new_project(**attributes)
    users(:fiona).projects.new(name: "Snake Charmer", description: "Plays snake.", repo_url: "https://github.com/fiona/snake", **attributes)
  end

  def upload(name, content_type = "image/png")
    Rack::Test::UploadedFile.new(file_fixture(name), content_type)
  end

  test "a valid project with a public repo saves" do
    stub_github(:public) do
      project = new_project(repo_url: " github.com/fiona/snake.git ", name: "  Snake   Charmer ", demo_url: "snake.example.com")
      assert project.save, project.errors.full_messages.inspect
      assert_equal "https://github.com/fiona/snake", project.repo_url
      assert_equal "Snake Charmer", project.name
      assert_equal "https://snake.example.com", project.demo_url
    end
  end

  test "name and description are required; the repo can wait until shipping" do
    project = users(:fiona).projects.new(repo_url: "  ")

    assert_not project.valid?
    assert_equal %i[ name description ], project.errors.attribute_names
    assert_nil project.repo_url, "a blank repo is stored as none"
  end

  test "a project without a repo can't ship until it has one" do
    project = new_project(repo_url: nil)

    repo = project.ship_requirements.find { it.key == :repo_url }
    assert_not repo.met
    assert_equal "add its GitHub repo", repo.todo
    assert_not project.ready_to_ship?
  end

  test "the repo must be a github.com repo link, checked without calling GitHub" do
    stub_github(:public) do |requested|
      project = new_project(repo_url: "https://gitlab.com/fiona/snake")
      assert_not project.valid?
      assert_match "must be a GitHub repository link", project.errors[:repo_url].first
      assert_empty requested
    end
  end

  test "the repo must exist on GitHub" do
    stub_github(:missing) do
      project = new_project
      assert_not project.valid?
      assert_match "isn't a public repository", project.errors[:repo_url].first
    end
  end

  test "GitHub being down is a friendly error, not a crash" do
    stub_github(:down) do
      project = new_project
      assert_not project.valid?
      assert_match "GitHub didn't answer", project.errors[:repo_url].first
    end
  end

  test "the repo is only checked again when it changes" do
    stub_github(:public) do |requested|
      projects(:knight_rider).update!(name: "Knight Rider 2")
      assert_empty requested
    end
  end

  test "the demo link must be a web address" do
    [ "javascript:alert(1)", "ftp://example.com/x", "https://localhost", "not a url" ].each do |url|
      stub_github(:public) do
        project = new_project(demo_url: url)
        assert_not project.valid?, url
        assert project.errors[:demo_url].any?, url
      end
    end
  end

  test "a blank demo link is fine" do
    stub_github(:public) { assert new_project(demo_url: "  ").valid? }
  end

  test "cover images must really be PNG, JPEG or WEBP" do
    stub_github(:public) do
      assert new_project(cover_image: upload("cover.png")).valid?
      assert new_project(cover_image: upload("cover.webp", "image/webp")).valid?

      project = new_project(cover_image: upload("not-an-image.png"))
      assert_not project.valid?
      assert_equal [ "must be a PNG, JPEG or WEBP image" ], project.errors[:cover_image]
    end
  end

  test "cover images can be at most 10MB" do
    stub_github(:public) do
      project = new_project(cover_image: upload("cover.png"))
      project.cover_image.blob.byte_size = Project::COVER_MAX_SIZE + 1
      assert_not project.valid?
      assert_match "10 MB or smaller", project.errors[:cover_image].first
    end
  end

  test "length limits" do
    stub_github(:public) do
      project = new_project(name: "x" * 81, description: "x" * 2_001)
      assert_not project.valid?
      assert_equal %i[ name description ], project.errors.attribute_names
    end
  end

  test "cover variants are resized to fit and never cropped" do
    variants = Project.reflect_on_attachment(:cover_image).named_variants

    variants.each_value do |variant|
      assert_equal [ :resize_to_limit, :format ], variant.transformations.keys, "no resize_to_fill"
    end
  end
end
