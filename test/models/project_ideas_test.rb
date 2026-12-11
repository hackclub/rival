require "test_helper"

class ProjectIdeasTest < ActiveSupport::TestCase
  test "every starter idea would save as a project" do
    ProjectIdeas::GAMES.each do |game, ideas|
      assert ideas.size >= 2, "#{game} needs ideas to cycle through"
      ideas.each do |idea|
        project = users(:fiona).projects.new(**idea)
        assert project.valid?, "#{idea[:name]}: #{project.errors.full_messages.to_sentence}"
      end
    end
  end

  test "names are unique, so the next idea for a game can be found" do
    names = ProjectIdeas::GAMES.values.flatten.map { it[:name] }
    assert_equal names.uniq, names
  end
end
