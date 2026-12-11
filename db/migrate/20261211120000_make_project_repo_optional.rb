class MakeProjectRepoOptional < ActiveRecord::Migration[8.1]
  # A project can start without a repo; it's needed to ship (Project#ship_requirements).
  # Ships keep theirs required.
  def change
    change_column_null :projects, :repo_url, true
  end
end
