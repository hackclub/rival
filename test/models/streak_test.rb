require "test_helper"

class StreakTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 12, 31)

  # `pattern`, oldest first and ending yesterday: "x" coded 15+ min, "." didn't.
  def streak(pattern, today_seconds: 0)
    days = pattern.chars.each_with_index.to_h { |c, i| [ TODAY - pattern.size + i, c == "x" ? 1800 : 0 ] }
    Streak.new(days.merge(TODAY => today_seconds), today: TODAY)
  end

  test "pieces and multipliers grow with the streak" do
    assert_equal [ 2, :pawn, 1.0 ], streak("xx").then { [ it.days, it.piece.key, it.multiplier ] }
    assert_equal [ :knight, 1.05 ], streak("xxx").then { [ it.piece.key, it.multiplier ] }
    assert_equal :bishop, streak("x" * 7).piece.key
    assert_equal :rook, streak("x" * 14).piece.key
    assert_equal [ :queen, 1.25 ], streak("x" * 30).then { [ it.piece.key, it.multiplier ] }
  end

  test "today counts once it reaches 15 minutes and never breaks the streak" do
    assert_equal 2, streak("xx", today_seconds: 600).days
    assert_equal 3, streak("xx", today_seconds: 900).days
    assert streak("xx", today_seconds: 900).today_counted?
    assert_equal 5 * 60, streak("xx", today_seconds: 600).seconds_left_today
  end

  test "a new piece gives a rest token, which covers a missed day" do
    s = streak("xxx.x")
    assert_equal 4, s.days
    assert_equal 0, s.tokens
    assert_equal :rested, s.day(TODAY - 2).state
  end

  test "tokens cap at two" do
    assert_equal 2, streak("x" * 14).tokens
  end

  test "a missed day with no token steps down one piece, not to zero" do
    # 14 days (Rook, 2 tokens), three misses: two covered, the third steps down.
    s = streak("x" * 14 + "...")
    assert_equal 7, s.days
    assert_equal :bishop, s.piece.key
    assert_equal 14, s.longest
    assert_equal :stepped_down, s.day(TODAY - 1).state
  end

  test "a pawn steps down to no streak" do
    assert_equal 0, streak("xx.").days
  end

  test "no streak to lose: missed days are just missed" do
    assert_equal :missed, streak("..x").day(TODAY - 3).state
    assert_equal 1, streak("..x").days
  end

  test "bonus is each counted day's seconds times its multiplier minus one" do
    # Days 3 and 4 are Knight days (×1.05) at 1800 s each.
    assert_in_delta 2 * 1800 * 0.05, streak("xxxx").bonus_seconds, 0.01
  end

  test "labels" do
    assert_equal %w[ ×1 ×1.05 ×1.1 ×1.15 ×1.25 ], Streak::PIECES.map(&:multiplier_label)
  end
end
