# Rival's dates: Hackatime time counts from the first day (Hackatime::START_DATE)
# to the last, inclusive.
module Program
  # Where Rival lives, for links that leave the site (like posts in Slack).
  URL = "https://rival.hackclub.com".freeze
  DATES = (Hackatime::START_DATE..Date.new(2027, 2, 1)).freeze
  # Day 1 on the stats page only. Everything else counts from DATES.begin.
  STATS_DAY_ONE = Date.new(2026, 12, 14)

  # Which day of Rival `date` is (1 on the first); 0 or less before it starts,
  # more than DATES.count once it's over.
  def self.day(date = Date.current) = (date - DATES.begin).to_i + 1
end
