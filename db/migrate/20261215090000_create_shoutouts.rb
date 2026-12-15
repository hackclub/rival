class CreateShoutouts < ActiveRecord::Migration[8.1]
  def change
    # A post in #rival cheering someone on (Shoutout). One row per thing that
    # happened (kind + key), so nothing is ever announced twice.
    create_table :shoutouts do |t|
      t.string :kind, null: false
      t.string :key, null: false
      t.references :user, foreign_key: true # nil for the podium, which names several people
      t.jsonb :payload, null: false, default: {}
      t.string :state, null: false, default: "queued"
      t.datetime :post_after, null: false
      t.datetime :posted_at
      t.integer :variant
      t.string :slack_ts
      t.string :error
      t.timestamps
    end
    add_index :shoutouts, %i[ kind key ], unique: true
    add_index :shoutouts, %i[ state post_after ]
    add_index :shoutouts, :posted_at

    # They asked Mr. P not to @mention them in #rival (or DM them, if he ever does). Set by them on Standings, or by an admin.
    add_column :users, :slack_muted, :boolean, null: false, default: false
  end
end
