class AddSlackDisplayNameToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :slack_display_name, :string
  end
end
