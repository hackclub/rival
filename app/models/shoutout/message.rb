# What a Shoutout says in #rival, in Mr. P's voice: what happened, then his
# take on it in italics. Each kind has a few wordings (variants), taken in
# turn so the channel doesn't read like a bot.
#
# People are named by Slack mention, so Slack shows the name they chose
# there, never their real name. Anything people typed (project names and
# descriptions) is escaped, so it can't ping the channel.
class Shoutout::Message
  PIECE_ICONS = { knight: "♞", bishop: "♝", rook: "♜", queen: "♛" }.freeze
  PLACE_ICONS = %w[ 🥇 🥈 🥉 ].freeze
  DESCRIPTION_MAX = 280
  # Who's named in the podium when they can't be (muted, or not on Slack).
  ANONYMOUS = "an anonymous builder".freeze

  PROMOTION = [
    "%{icon} %{you} was promoted to *%{piece}*! %{days} days of coding in a row, and their hours now earn a %{multiplier} pawn boost.\n" \
    "_Mr. P saluted so hard he fell over. %{next}_",
    "%{icon} Promotion on the board: %{you} is a *%{piece}* now, %{days} days into their streak.\n" \
    "_Mr. P is still a pawn and is trying very hard not to be jealous. %{next}_",
    "%{icon} %{you} just hit day %{days} and moved up to *%{piece}*. Every hour now pays %{multiplier}.\n" \
    "_Mr. P would like everyone to know he saw this coming. %{next}_",
    "%{icon} Make way: %{you} reached *%{piece}* with a %{days}-day streak!\n" \
    "_Mr. P is doing a victory hop. Pawns can't do much else. %{next}_"
  ].freeze

  LOCK_IN = [
    "🔒 %{you} just locked in: *%{hours} hours* on *%{project}*, shipped by Sunday.\n" \
    "_Mr. P wrote it down. In pen._",
    "🔒 Public promise: %{you} will put %{hours} hours into *%{project}* and ship it by Sunday, with %{bonus} bonus pawns on the line.\n" \
    "_You all heard it. Mr. P will be checking in._",
    "🔒 It's official: %{you} is locking in on *%{project}*. %{hours} hours and a ship by Sunday.\n" \
    "_Want to lock in alongside them? %{cta}_",
    "🔒 %{you} has %{hours} hours and a Sunday deadline set for *%{project}*.\n" \
    "_Mr. P is already clearing a spot for the ship alert._"
  ].freeze

  SHIP = [
    "🚢 *New ship alert!!* %{you} just shipped *%{project}*.\n" \
    "_Mr. P challenged it to a game and lost. Your turn._",
    "🚢 *New ship alert!!* *%{project}* by %{you} is out in the wild, after %{hours} of building.\n" \
    "_Give it a go and tell them what you think in the thread!_",
    "🚢 *New ship alert!!* %{you} shipped *%{project}* after %{hours} of work.\n" \
    "_Mr. P is showing it to everyone he knows. Which is mostly other pawns._",
    "🚢 *New ship alert!!* Fresh off the board: *%{project}* by %{you}.\n" \
    "_Think you can beat it? Mr. P couldn't._"
  ].freeze

  # The podium's wordings, each with its own line about 4th place.
  PODIUM = [
    [ "🏆 *The week of %{week} is in the books!* Here's your podium:\n%{places}%{fourth}\n\n" \
      "_Mr. P is already rooting for next week. A new week started Monday, so the board is wide open._",
      "So close: %{fourth} came 4th, just %{gap} off the podium." ],
    [ "🏆 *Final standings, week of %{week}:*\n%{places}%{fourth}\n\n" \
      "_Mr. P bowed to all of you. New week, new board: %{cta}._",
      "Keep an eye on %{fourth}: 4th place, only %{gap} behind third." ],
    [ "🏆 *Another week, another podium!* Week of %{week}:\n%{places}%{fourth}\n\n" \
      "_Mr. P has a feeling next week's podium will look different. Prove him right._",
      "%{fourth} finished 4th, %{gap} short of a medal. Next week is theirs to take." ]
  ].freeze

  attr_reader :variant, :text

  # The message for `shoutout`, or nil if it can't go out any more (they've
  # been muted, or the ship is gone). `variant` is taken modulo the wordings.
  def self.for(shoutout, variant:)
    builder = :"#{shoutout.kind}_message"
    new(shoutout, variant).then { it.send(builder) ? it : nil }
  end

  def initialize(shoutout, variant)
    @shoutout = shoutout
    @payload = shoutout.payload
    @variant = variant
    @image_url = nil
  end

  def image? = @image_url.present?

  # Block Kit: the words, then for a ship its description, screenshot and links.
  def blocks(image: true)
    blocks = [ section(@body) ]
    blocks << section(@details) if @details
    blocks << { type: "image", image_url: @image_url, alt_text: @image_alt } if image && image?
    blocks << section(@links) if @links
    blocks
  end

  def promotion_message
    return unless nameable?

    piece = Streak::PIECES.find { it.key.to_s == @payload["piece"] } or return
    next_piece = Streak::PIECES.find { it.from_day > piece.from_day }
    upcoming = next_piece ? "#{next_piece.name} is #{next_piece.from_day - @payload["days"].to_i} days away." : "Nobody outranks a Queen."
    say PROMOTION, icon: PIECE_ICONS.fetch(piece.key), you: you, piece: piece.name, days: @payload["days"],
                   multiplier: piece.multiplier_label, next: upcoming
  end

  def lock_in_message
    return unless nameable?

    say LOCK_IN, you: you, hours: @payload["hours"], bonus: @payload["bonus"], project: Slack.escape(@payload["project"]),
                 cta: Slack.link("#{Program::URL}/projects", "Pick your hours on Rival")
  end

  def ship_message
    return unless nameable?

    ship = Ship.find_by(id: @payload["ship_id"]) or return
    return if ship.changes_requested? # sent back before it went out: nothing to cheer yet
    say SHIP, you: you, project: Slack.escape(ship.name), hours: duration(ship.hackatime_seconds)

    description = ship.description.squish.truncate(DESCRIPTION_MAX)
    @details = "> #{Slack.escape(description)}" if description.present?
    @links = "#{Slack.link(ship.demo_url, "▶ Play it")}   ·   #{Slack.link(ship.repo_url, "See the code")}"
    @image_url = screenshot_url(ship.project)
    @image_alt = "#{ship.name}'s screenshot".first(2_000)
    true
  end

  def podium_message
    places = Array(@payload["places"])
    users = User.where(id: places.pluck("user_id")).index_by(&:id)
    lines = places.first(3).each_with_index.map do |place, i|
      line = "#{PLACE_ICONS[i]} #{name(users[place["user_id"]])} · #{duration(place["seconds"])}"
      place["pawns"] ? "#{line} · +#{place["pawns"]} pawns" : line
    end

    wording, fourth_wording = PODIUM[variant % PODIUM.size]
    fourth = ""
    if (fourth_place = places[3])
      gap = places[2]["seconds"].to_i - fourth_place["seconds"].to_i
      fourth = "\n\n#{format(fourth_wording, fourth: name(users[fourth_place["user_id"]]), gap: gap_words(gap))}"
    end

    @variant = variant % PODIUM.size
    @body = format(wording, week: Date.iso8601(@payload["week_start"]).strftime("%b %-d"), places: lines.join("\n"), fourth:,
                            cta: Slack.link("#{Program::URL}/standings", "see where you stand"))
    @text = @body.lines.first.strip
    true
  end

  private

  def nameable? = Shoutout.nameable?(@shoutout.user)
  def you = Slack.mention(@shoutout.user.slack_id)
  def name(user) = Shoutout.nameable?(user) ? Slack.mention(user.slack_id) : ANONYMOUS

  # Fills in this message's wording of `wordings`. The first line is the
  # notification's text.
  def say(wordings, **values)
    @variant = variant % wordings.size
    @body = format(wordings[@variant], **values)
    @text = @body.lines.first.strip
    true
  end

  def section(text) = { type: "section", text: { type: "mrkdwn", text: } }

  # "12.5 hours", or minutes under an hour.
  def duration(seconds)
    seconds = seconds.to_i
    return "#{seconds / 60} #{"minute".pluralize(seconds / 60)}" if seconds < 3600

    hours = (seconds / 3600.0).round(1)
    "#{format("%g", hours)} #{"hour".pluralize(hours == 1 ? 1 : 2)}"
  end

  def gap_words(seconds) = seconds < 60 ? "a whisker" : duration(seconds)

  # A public link to the project's screenshot, sized and made for Slack (which
  # can't show WebP), or nil without one. Through the app, so it doesn't expire.
  def screenshot_url(project)
    return unless project&.screenshot&.attached?

    variant = project.screenshot.variant(:slack).processed
    Rails.application.routes.url_helpers.rails_storage_proxy_url(variant, host: URI(Program::URL).host, protocol: "https")
  rescue StandardError => e
    Rails.logger.warn("[shoutout] no screenshot for project #{project&.id}: #{e.class}")
    nil
  end
end
