# When we added them to the #rival Slack channel (JoinSlackChannelJob), so it
# only happens once.
class AddSlackChannelJoinedAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :slack_channel_joined_at, :datetime
  end
end
