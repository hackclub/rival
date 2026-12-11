require "test_helper"

class StreaksHelperTest < ActionView::TestCase
  TODAY = Date.new(2026, 12, 11)

  def current_user = @user
  helper_method :current_user

  setup { @user = Struct.new(:longest_streak_days, :hackatime_linked?).new(7, true) }

  test "new users can start a project without opening the calendar" do
    @streak = Streak.new({}, today: TODAY)
    @setup_projects = []
    render template: "streaks/show"

    assert_select "#streak_title", "Start a streak"
    assert_select ".streak-board--start"
    assert_select ".streak-strip__progress", 0
    assert_select ".streak-strip__today button.streak-setup[data-action='dialog#open']", /Create your first project/
    assert_select ".streak-calendar button[aria-haspopup=dialog]", 1
    assert_select ".streak-week", 0
    assert_select ".streak-strip__rank", 0
  end

  test "the setup picker links to the chosen project outside the streak frame" do
    @streak = Streak.new({}, today: TODAY)
    @setup_projects = [ [ 1, "Knight Rider" ], [ 2, "Center Hog" ] ]
    render template: "streaks/show"

    assert_select "dialog[aria-labelledby=streak_setup_title] a[data-turbo-frame='_top']", 2
    assert_select "a[href=?]", projects_path(project: 2), "Center Hog"
  end

  test "a partial day shows the minutes logged and the time left" do
    @streak = Streak.new({ TODAY => 6.minutes.to_i }, today: TODAY)
    render template: "streaks/show"

    assert_select ".streak-strip__headline", "9 min left today"
    assert_select ".streak-week .streak-day", 7
    assert_select ".streak-week .streak-day--today[aria-current=date]", 1
    assert_select ".streak-month .streak-day", 31
    assert_select "label[for=streak_today]", /6 of 15 min/
    assert_select "progress#streak_today[value='360'][max='900']"
  end

  test "the board previews a promotion without awarding it early" do
    days = ((TODAY - 6)...TODAY).index_with { Streak::COUNTED_SECONDS }
    @streak = Streak.new(days.merge(TODAY => 601), today: TODAY)
    render template: "streaks/show"

    assert_select ".streak-board--knight"
    assert_select ".streak-strip__rank", /Knight · ×1.05 pawns/
    assert_select ".streak-strip__headline", "5 more minutes to reach Bishop."
    assert_select ".streak-strip__meter progress[value='601'][max='900']"
    assert_select ".streak-calendar__next", "Bishop in 1 day · ×1.1"
  end

  Streak::PIECES.drop(1).each do |piece|
    test "the board promotes Mr. P to #{piece.name} on day #{piece.from_day}" do
      days = ((TODAY - piece.from_day + 1)..TODAY).index_with { Streak::COUNTED_SECONDS }
      @streak = Streak.new(days, today: TODAY)
      render template: "streaks/show"

      assert_select ".streak-board--#{piece.key} .streak-board__player--promoted"
      assert_select ".streak-strip__headline", "Promoted to #{piece.name}!"
      assert_select ".streak-strip__rank", /#{piece.name} · #{piece.multiplier_label} pawns/
      assert_select ".streak-calendar__next", "Queen is the highest rank." if piece.key == :queen
    end
  end

  test "today keeps its marker after counting in both the week and month" do
    @streak = Streak.new({ TODAY => Streak::COUNTED_SECONDS }, today: TODAY)
    render template: "streaks/show"

    assert_select ".streak-week .streak-day--done[aria-current=date][aria-label=?]", "Dec 11 · 15m · Reached Pawn"
    assert_select ".streak-board--pawn .streak-board__player--promoted"
    assert_select ".streak-strip__headline", "First day complete!"
    assert_select ".streak-month .streak-day--done input[aria-current=date] + [aria-hidden=true]", "11"
    assert_select ".streak-ladder [aria-current=true] strong", "Pawn"
    assert_select "label[for=streak_today]", /Daily goal met/
  end

  test "rest tokens preserve the rank and extra coding time caps the meter" do
    days = ((TODAY - 4)..(TODAY - 2)).index_with { 1800 }
    @streak = Streak.new(days.merge(TODAY => 3600), today: TODAY)
    render template: "streaks/show"

    assert_select ".streak-month .streak-day--rest input[aria-label=?]", "Dec 10 · Rest token used"
    assert_select ".streak-board--knight"
    assert_select ".streak-board__player--promoted", 0
    assert_select ".streak-strip__meter progress[value='900'][max='900']"
    assert_select ".streak-ladder [aria-current=true] strong", "Knight"
    assert_select "progress#streak_today[value='900'][max='900']"
    assert_select "label[for=streak_today]", /1h 00m/
  end
end
