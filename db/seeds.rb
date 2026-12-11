# This file should ensure the existence of records required to run the application in every environment (production,
# development, test). The code here should be idempotent so that it can be executed at any point in every environment.
# The data can then be loaded with the bin/rails db:seed command (or created alongside the database with db:setup).
#
# Example:
#
#   ["Action", "Comedy", "Drama", "Horror"].each do |genre_name|
#     MovieGenre.find_or_create_by!(name: genre_name)
#   end

# Demo prizes so the shop isn't empty in development. Priced from what they
# cost us (Economy), like an admin would. Safe to run again.
if Rails.env.development?
  [
    [ "Rival stickers", "A sheet of Rival and Mr. P stickers for your laptop.", "swag", 4 ],
    [ "Rival t-shirt", "Soft black tee with the Rival logo on the front.", "swag", 20 ],
    [ "Domain for a year", "Any .com, .dev or .io domain for your bot's home page.", "software", 15 ],
    [ "JetBrains license", "A year of any JetBrains IDE.", "software", 60 ],
    [ "Raspberry Pi 5", "Run your bot on its own little computer, 24/7.", "hardware", 80 ],
    [ "Mechanical keyboard", "Hot-swappable 75% keyboard. Clacky.", "hardware", 100 ],
    [ "Chess set", "A wooden tournament chess set, for when the bots get too good.", "other", 40 ],
    [ "$50 project grant", "Money for anything your bot needs: servers, APIs, parts.", "grants", 50 ]
  ].each do |name, description, category, dollars|
    ShopItem.find_or_create_by!(name:) do |item|
      item.description = description
      item.category = category
      item.cost_dollars = dollars
    end
  end
end

# A demo streak for the first account, so the streak strip has a week for
# Mr. P to walk through in development. (The standings' demo players aren't
# stored: see Standings::Demo.) Safe to run again.
if Rails.env.development?
  week_start = Standings.current_week_start
  # The first real account gets a week to walk through: a Bishop on day 11,
  # with Tuesday covered by a rest day. Overwrites the 12 days before today,
  # never today (Hackatime fills that in).
  if (me = User.order(:id).first) &&
     (bot = me.rival_hackatime_projects.first)
    today = me.today
    rest = week_start + 1
    ((today - 12)...today).each do |day|
      seconds = day == rest ? 0 : (60 + (day.jd * 37) % 90) * 60
      DailyActivity.upsert({ user_id: me.id, day:, hackatime_seconds: { bot => seconds }, fetched_at: Time.current },
                           unique_by: %i[ user_id day ], update_only: %i[ hackatime_seconds fetched_at ])
    end
    ActivitySync.new(me).recompute
  end
end
