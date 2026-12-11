# Someone's streak: a chess piece that grows the more days in a row they code
# on their Rival projects, and multiplies the pawns those hours earn.
#
#   Pawn (day 1) ×1 · Knight (day 3) ×1.05 · Bishop (day 7) ×1.1
#   Rook (day 14) ×1.15 · Queen (day 30) ×1.25
#
# Kept small on purpose: an hour's prizes have to fit the budget even at the
# top of the ladder (see Economy).
#
# A day counts at COUNTED_SECONDS (15 minutes). Reaching a new piece gives a
# rest token (hold at most MAX_TOKENS), which covers a missed day by itself.
# A missed day with no token steps you down one piece, to that piece's first
# day: a Rook on day 19 becomes a Bishop on day 7, never back to zero (a Pawn
# steps down to no streak).
#
# Worked out fresh from the days every time, so it's always the same answer
# for the same days. Today never breaks a streak: it counts once it reaches
# 15 minutes, and is otherwise still open.
class Streak
  COUNTED_SECONDS = 15 * 60
  MAX_TOKENS = 2

  Piece = Data.define(:key, :name, :from_day, :multiplier) do
    def image(color = "w") = "chess/#{color}#{key == :knight ? "N" : name[0]}.svg"
    def multiplier_label = "×#{format("%g", multiplier)}"
  end

  PIECES = [
    Piece.new(key: :pawn, name: "Pawn", from_day: 1, multiplier: 1.0),
    Piece.new(key: :knight, name: "Knight", from_day: 3, multiplier: 1.05),
    Piece.new(key: :bishop, name: "Bishop", from_day: 7, multiplier: 1.1),
    Piece.new(key: :rook, name: "Rook", from_day: 14, multiplier: 1.15),
    Piece.new(key: :queen, name: "Queen", from_day: 30, multiplier: 1.25)
  ].freeze

  # What happened on one day: :counted, :rested (a token covered it),
  # :stepped_down, :missed (no streak to lose), :today (still open) or
  # :counted_today.
  Day = Data.define(:date, :seconds, :state, :multiplier, :promoted_to)

  def self.piece_for(days) = PIECES.reverse.find { days >= it.from_day }

  attr_reader :days, :tokens, :longest, :history, :today

  # `seconds_by_day`: Date => seconds on Rival projects. `today` is their
  # today, in their own time zone. History starts at the first day given.
  def initialize(seconds_by_day, today:)
    @today = today
    @seconds = seconds_by_day
    @days = 0
    @tokens = 0
    @longest = 0
    @history = []
    walk
  end

  def piece = self.class.piece_for(days)
  def active? = days.positive?
  def multiplier = (piece || PIECES.first).multiplier
  def next_piece = PIECES.find { it.from_day > days }
  def days_to_next = next_piece && next_piece.from_day - days

  def today_seconds = @seconds.fetch(today, 0)
  def today_counted? = today_seconds >= COUNTED_SECONDS
  def seconds_left_today = [ COUNTED_SECONDS - today_seconds, 0 ].max

  # Seconds of extra pawn time the streak has earned: each counted day's
  # seconds × (its multiplier − 1). 3600 of them make a pawn.
  def bonus_seconds = history.sum { it.state.in?(%i[ counted counted_today ]) ? it.seconds * (it.multiplier - 1) : 0 }

  def day(date) = history.find { it.date == date }

  private

  def walk
    first = @seconds.keys.min
    return unless first

    (first..today).each do |date|
      seconds = @seconds.fetch(date, 0)
      if seconds >= COUNTED_SECONDS
        count(date, seconds)
      elsif date == today
        @history << Day.new(date:, seconds:, state: :today, multiplier: multiplier, promoted_to: nil)
      else
        miss(date, seconds)
      end
    end
  end

  def count(date, seconds)
    before = piece
    @days += 1
    @longest = [ @longest, @days ].max
    promoted = piece if piece != before && piece.from_day == @days
    @tokens = [ @tokens + 1, MAX_TOKENS ].min if promoted && promoted.from_day > 1
    state = date == today ? :counted_today : :counted
    @history << Day.new(date:, seconds:, state:, multiplier: piece.multiplier, promoted_to: promoted)
  end

  def miss(date, seconds)
    state =
      if @days.zero? then :missed
      elsif @tokens.positive? then @tokens -= 1; :rested
      else
        lower = PIECES[PIECES.index(piece) - 1] if PIECES.index(piece).positive?
        @days = lower ? lower.from_day : 0
        :stepped_down
      end
    @history << Day.new(date:, seconds:, state:, multiplier: 1.0, promoted_to: nil)
  end
end
