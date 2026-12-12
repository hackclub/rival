# Where to post their prizes, from Hack Club Auth's address claim. Encrypted
# JSON (see User#address), so it's text.
class AddAddressToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :address, :text
  end
end
