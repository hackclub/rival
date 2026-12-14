require "test_helper"

class StatsHelperTest < ActionView::TestCase
  test "axis dates every week, with the month whenever the shown date before was in another" do
    labels = Program::DATES.each_with_index.map { |date, index| stat_axis_date(date, index) }
    shown = labels.map { Nokogiri::HTML.fragment(it).text }.reject(&:empty?)
    assert_equal [ "Dec 1", "8", "15", "22", "29", "Jan 5", "Jan 12", "19", "26" ], shown
    assert_includes labels[7], "stats__column-date--minor", "phones skip every other one"
    assert_not_includes labels[14], "stats__column-date--minor"
  end

  test "axis tops are round, and big ticks are short" do
    assert_equal [ 1, 200, 50_000 ], [ 0, 158.9, 23_677 ].map { stat_axis_max(it) }
    assert_equal [ "50k", "25k", "0" ], stat_ticks(50_000)
    assert_equal [ "5", "2.5", "0" ], stat_ticks(5)
  end
end
