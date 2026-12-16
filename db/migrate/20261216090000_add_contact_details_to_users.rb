class AddContactDetailsToUsers < ActiveRecord::Migration[8.1]
  def change
    # For shipping prizes, from Hack Club Auth's phone and birthdate scopes.
    # Both encrypted at rest (User), so they're text, the birthdate as YYYY-MM-DD.
    add_column :users, :phone_number, :text
    add_column :users, :birthdate, :text
  end
end
