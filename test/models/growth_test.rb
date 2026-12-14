require "test_helper"

class GrowthTest < ActiveSupport::TestCase
  START = Program::DATES.begin

  # `patterns`: one string per builder, a character per day from the start,
  # "x" coded (10 minutes), "." didn't.
  def code(*patterns)
    patterns.each_with_index.map do |pattern, index|
      user = User.create!(hca_id: "ident!growth#{index}", first_name: "Growth#{index}")
      pattern.chars.each_with_index do |char, day|
        next unless char == "x"
        DailyActivity.create!(user:, day: START + day, seconds: 600, fetched_at: Time.current)
      end
      user
    end
  end

  test "states by how long it's been since someone last coded" do
    assert_equal "new", Growth.state(nil, coded: true)
    assert_equal %w[ current current reactivated reactivated resurrected ],
                 [ 1, 6, 7, 29, 30 ].map { Growth.state(it, coded: true) }
    assert_equal %w[ at_risk_wau at_risk_wau at_risk_mau at_risk_mau dormant ],
                 [ 1, 6, 7, 29, 30 ].map { Growth.state(it, coded: false) }
  end

  test "each finished day's states and who moved where, with today apart" do
    code "xxx.x", "x....", ".xx.."
    growth = Growth.new(today: START + 4)

    days = growth.days
    assert_equal 4, days.size, "today's not finished"
    assert_equal({ "new" => 2 }, days[0].counts)
    assert_equal({ "current" => 1, "at_risk_wau" => 1, "new" => 1 }, days[1].counts)
    assert_equal({ "new" => { "current" => 1, "at_risk_wau" => 1 } }, days[1].transitions)
    assert_equal [ 0, 3, 3 ], [ days[3].dau, days[3].wau, days[3].mau ]

    rates = growth.pooled_rates.last
    assert_in_delta 2 / 3.0, rates[:nurr], 0.001, "two of three new builders came back the next day"
    assert_in_delta 1 / 3.0, rates[:curr], 0.001, "of three current builders leaving a day, one kept coding"

    h = growth.to_h
    assert_equal Program::DATES.count, h[:days].size
    assert_equal 1, h[:today][:dau], "only the first builder has coded today so far"
    assert h[:days].last[:future]
    assert_equal({ date: START + 3, dau: 0, wau: 3, mau: 3 }, h[:latest].except(:curr))
  end

  test "a few minutes isn't coding, and red-flagged accounts don't count" do
    quick, flagged = code "x", "x"
    quick.daily_activities.update_all(seconds: Growth::ACTIVE_SECONDS - 1)
    flagged.update!(hackatime_trust_level: "red")

    assert_empty Growth.new(today: START + 1).days.first.counts
  end

  test "projects the rest of Rival either way new builders come, once someone's kept coding" do
    code "xxxx", "xx..", ".xxx", "..xx"
    projections = Growth.new(today: START + 4).to_h[:projections]

    flat, word_of_mouth = projections.values_at("flat", "word_of_mouth")
    assert_equal Program::DATES.count, flat[:rows].size
    assert flat[:levers].any?
    assert flat[:levers].each_cons(2).all? { |a, b| a[:lift] >= b[:lift] }, "best lever first"
    assert word_of_mouth[:baseline_dau].finite?
  end

  test "nothing projected before anyone's coded two days running" do
    code "x..."
    assert_nil Growth.new(today: START + 4).to_h[:projections]["flat"]
  end
end
