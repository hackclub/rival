# Streaks (a chess-piece ladder that multiplies pawns), weekly standings and a
# prize to save for. See app/models/streak.rb and app/models/standings.rb.
class CreateStreaksAndStandings < ActiveRecord::Migration[8.1]
  def change
    # One row per person per day (in their own time zone): what Hackatime says
    # they coded that day, by Hackatime project, and how much of it was on
    # their Rival projects.
    create_table :daily_activities do |t|
      t.references :user, null: false, foreign_key: true
      t.date :day, null: false
      t.jsonb :hackatime_seconds, null: false, default: {} # Hackatime project name => seconds
      t.integer :seconds, null: false, default: 0 # on their Rival projects
      t.decimal :multiplier, precision: 4, scale: 2, null: false, default: 1
      t.references :ship, foreign_key: { on_delete: :nullify } # whose ship paid this day's streak bonus
      t.datetime :fetched_at, null: false
      t.timestamps
    end
    add_index :daily_activities, %i[ user_id day ], unique: true
    add_index :daily_activities, :day

    change_table :users, bulk: true do |t|
      t.string :time_zone
      t.integer :streak_days, null: false, default: 0
      t.integer :longest_streak_days, null: false, default: 0
      t.datetime :activity_synced_at
      t.references :goal_shop_item, foreign_key: { to_table: :shop_items, on_delete: :nullify }
      t.datetime :goal_set_at
    end

    add_column :ships, :streak_bonus_pawns, :integer, null: false, default: 0

    # Pawns paid to a week's top 3. One row per place, so a week is never paid twice.
    create_table :standings_awards do |t|
      t.references :user, null: false, foreign_key: true
      t.date :week_start, null: false
      t.integer :place, null: false
      t.integer :pawns, null: false
      t.integer :seconds, null: false
      t.timestamps
    end
    add_index :standings_awards, %i[ week_start place ], unique: true
  end
end
