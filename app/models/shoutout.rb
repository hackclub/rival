# A post in #rival cheering someone on: their streak reaching Knight or
# higher, a lock-in (a public promise), a ship, or the weekly podium.
#
# It's recorded the moment it happens, once per thing (kind + key, so nothing
# is announced twice), and posted a little later by PostShoutoutsJob, so the
# channel feels like someone noticed rather than a feed:
#
# - each waits a few random minutes first (DELAY);
# - posts are at least MIN_GAP apart, plus up to GAP_JITTER more, so two
#   things happening together still get a moment each;
# - at most DAILY_LIMIT go out in any 24 hours;
# - the podium goes first, then ships, promotions and lock-ins;
# - one that waited EXPIRES_AFTER without a turn is dropped, since old news
#   isn't a shoutout.
#
# Only people with a Slack account, who count in the standings
# (User#rankable?) and haven't been muted are named. Slack shows them by the
# name they chose there: mentions, never real names (Shoutout::Message).
class Shoutout < ApplicationRecord
  KINDS = %w[ podium ship promotion lock_in ].freeze # first in line first
  STATES = %w[ queued posting posted skipped expired failed ].freeze
  # Pawn is everyone's first day, so it isn't news.
  PROMOTED_PIECES = %i[ knight bishop rook queen ].freeze

  MIN_GAP = 20.minutes
  GAP_JITTER = 10.minutes
  DAILY_LIMIT = 12
  EXPIRES_AFTER = 12.hours
  # A week's podium is announced only this soon after the week ends.
  PODIUM_NEWS_FOR = 3.days
  # Minutes to wait before it can go out, picked at random from the range.
  DELAY = { "podium" => 0..10, "ship" => 2..8, "promotion" => 3..20, "lock_in" => 3..20 }.freeze

  belongs_to :user, optional: true

  validates :kind, inclusion: { in: KINDS }
  validates :state, inclusion: { in: STATES }

  scope :queued, -> { where(state: "queued") }
  # Posted, or being posted right now: what spaces the next one.
  scope :sent, -> { where.not(posted_at: nil) }

  # Their streak just reached Knight or higher (from ActivitySync#recompute,
  # with the days stored before). Each piece is announced once per person,
  # and only if it was reached today or yesterday: days filling in late (a
  # project's Hackatime projects picked later, say) aren't news.
  def self.promotion!(user, streak, days_before:)
    piece = streak.piece
    return unless piece && PROMOTED_PIECES.include?(piece.key)
    return if Streak.piece_for(days_before) == piece

    reached = streak.history.reverse_each.find(&:promoted_to)
    return unless reached&.promoted_to == piece && reached.date >= user.today - 1

    record("promotion", "#{user.id}:#{piece.key}", user:, payload: { piece: piece.key, days: streak.days })
  end

  def self.lock_in!(lock_in)
    record("lock_in", lock_in.id.to_s, user: lock_in.user,
           payload: { hours: lock_in.target_hours, bonus: lock_in.bonus_pawns, project: lock_in.project.name })
  end

  def self.ship!(ship) = record("ship", ship.id.to_s, user: ship.user, payload: { ship_id: ship.id })

  # A finished week's top 3, their prizes, and whoever came 4th (to say how
  # close they were). Not for a week where even first place had under an hour,
  # nor for one that ended days ago (paid by hand, say): that's not news.
  def self.podium!(standings)
    return if standings.ends_at < PODIUM_NEWS_FOR.ago

    entries = standings.entries.first(4)
    return if entries.empty? || entries.first.seconds < 1.hour

    prizes = StandingsAward.where(week_start: standings.week_start).pluck(:place, :pawns).to_h
    places = entries.map { { user_id: it.user.id, seconds: it.seconds, pawns: prizes[it.rank] } }
    record("podium", standings.week_start.iso8601, payload: { week_start: standings.week_start.iso8601, places: })
  end

  # Whether `user` can be named in #rival.
  def self.nameable?(user) = user.present? && user.slack_id.present? && user.rankable? && !user.slack_muted?

  # Posts the next shoutout that's due, if the channel's had its breather.
  # Returns it, or nil. Run by PostShoutoutsJob, one at a time.
  def self.post_next!(now = Time.current)
    queued.where(created_at: ...(now - EXPIRES_AFTER)).update_all(state: "expired", updated_at: now)
    return unless Slack.configured? && slot_open?(now)

    # Skipped ones (the person was muted since, say) don't use up the turn.
    queued.where(post_after: ..now).in_order_of(:kind, KINDS).order(:post_after, :id).limit(10).find { it.post! }
  end

  # Whether the last post was long enough ago and today's posts aren't used up.
  def self.slot_open?(now = Time.current)
    last = sent.order(posted_at: :desc).first
    return true unless last

    now >= last.posted_at + MIN_GAP + last.gap_jitter && sent.where(posted_at: (now - 1.day)..).count < DAILY_LIMIT
  end

  # Stored as it happens, or not at all if it's already there. An insert that
  # skips duplicates, so it's safe inside someone else's transaction (a ship).
  def self.record(kind, key, user: nil, payload: {})
    return if user && !nameable?(user)

    now = Time.current
    range = DELAY.fetch(kind)
    insert({ kind:, key:, user_id: user&.id, payload:, state: "queued",
             post_after: now + rand((range.begin * 60)..(range.end * 60)).seconds, created_at: now, updated_at: now },
           unique_by: %i[ kind key ])
  end
  private_class_method :record

  # The extra wait after this one, on top of MIN_GAP: random, but the same on
  # every check, so the next post doesn't just go at the first chance.
  def gap_jitter = Random.new(id).rand(GAP_JITTER.to_i).seconds

  # Posts it in #rival. True if it went. It's claimed first, so it can't go
  # out twice: if something dies mid-post it stays "posting" and isn't tried
  # again (at most once is right for a public channel).
  def post!
    now = Time.current
    return false unless self.class.where(id:, state: "queued").update_all(state: "posting", posted_at: now, updated_at: now) == 1

    message = Message.for(self, variant: next_variant)
    return finish(state: "skipped", posted_at: nil) unless message

    finish(state: "posted", variant: message.variant, slack_ts: send_to_slack(message))
  rescue Slack::RateLimited
    finish(state: "queued", posted_at: nil) # its turn comes round again
  rescue Slack::Error => e
    Rails.logger.warn("[slack] shoutout #{id} failed: #{e.message}")
    finish(state: "failed", posted_at: nil, error: e.message.first(255))
  end

  private

  # Without the screenshot if Slack couldn't fetch it: the words matter more.
  def send_to_slack(message)
    Slack.post(text: message.text, blocks: message.blocks)
  rescue Slack::RateLimited
    raise
  rescue Slack::Error
    raise unless message.image?
    Slack.post(text: message.text, blocks: message.blocks(image: false))
  end

  def finish(**attributes)
    update_columns(**attributes, updated_at: Time.current)
    attributes[:state] == "posted"
  end

  # The variant after the last one of this kind, so the same words never go
  # out twice in a row; a random one to start.
  def next_variant
    last = self.class.where(kind:).where.not(variant: nil).order(posted_at: :desc, id: :desc).pick(:variant)
    last ? last + 1 : rand(100)
  end
end
