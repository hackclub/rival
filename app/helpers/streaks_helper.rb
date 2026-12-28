module StreaksHelper
  # A piece in a white circle, e.g. the Bishop for a 9-day streak.
  def streak_medal(piece, size: :md, **options)
    piece ||= Streak::PIECES.first
    tag.span(class: class_names("streak-medal", "streak-medal--#{size}", options.delete(:class)), **options) do
      image_tag piece.image, alt: "", width: 45, height: 45
    end
  end

  # "6 min", "1 h 05 min".
  def short_duration(seconds)
    minutes = (seconds / 60.0).ceil
    minutes < 60 ? "#{minutes} min" : format("%d h %02d min", minutes / 60, minutes % 60)
  end

  def hours_label(seconds)
    hours, minutes = (seconds / 60).round.divmod(60)
    hours.zero? ? "#{minutes}m" : format("%dh %02dm", hours, minutes)
  end

  def streak_week_day(day, date, today:)
    state = streak_day_state(day, date, today)
    mark =
      case state
      when :done
        piece = Streak::PIECES.find { it.multiplier == day.multiplier }
        image_tag piece.image("b"), alt: "", width: 30, height: 30
      when :rest then tag.span("Ⅱ", class: "streak-week__rest")
      else tag.span(date.day)
      end

    tag.button type: "button", class: "streak-day streak-day--#{state}", disabled: date > today,
          data: { date: date.iso8601, action: "streak-calendar#select dialog#open" },
          aria: { label: streak_day_summary(day, date, today:), current: ("date" if date == today), haspopup: "dialog" } do
      safe_join([ tag.span(date.strftime("%a"), class: "streak-week__letter"), mark ])
    end
  end

  def streak_month_day(day, date, today:)
    state = streak_day_state(day, date, today)
    summary = streak_day_summary(day, date, today:)
    tag.label class: class_names("streak-day", "streak-day--#{state}", "streak-day--previous": date.month != today.month) do
      safe_join([
        tag.input(type: "radio", name: "streak_date", value: date.iso8601, class: "sr-only",
          checked: date == today, disabled: date > today, aria: { label: summary, current: ("date" if date == today) },
          data: { streak_calendar_target: "day", action: "change->streak-calendar#change", summary: }),
        tag.span(date.day, aria: { hidden: true })
      ])
    end
  end

  def streak_day_summary(day, date, today:)
    result =
      case streak_day_state(day, date, today)
      when :done then day.promoted_to ? "Reached #{day.promoted_to.name}" : "Counted"
      when :rest then "Rest token used"
      when :missed then "Rank dropped"
      when :empty then "No streak credit"
      when :today then "In progress"
      when :future then "Upcoming"
      end
    time = hours_label(day.seconds) if day && day.seconds.positive?
    [ date.strftime("%b %-d"), time, result ].compact.join(" · ")
  end

  private

  def streak_day_state(day, date, today)
    return :future if date > today
    return date == today ? :today : :empty unless day

    { counted: :done, counted_today: :done, rested: :rest, today: :today,
      stepped_down: :missed, missed: :empty }.fetch(day.state)
  end

  # When this week's lock-in pays, after its "+15 pawns".
  def lock_in_pays_when(lock_in)
    if lock_in.settled? then lock_in.met? ? " paid" : " missed"
    elsif lock_in.pays_on_approval? then " once your ship is approved"
    end
  end

  # How its shipping is going, on this week's lock-in.
  def lock_in_ship_status(lock_in)
    ship = lock_in.project&.latest_ship if lock_in.shipped_in_time?
    if ship.nil? then "not shipped yet"
    elsif ship.approved? then "approved ✓"
    elsif ship.changes_requested? then "sent back for changes"
    elsif ship.rejected? then "not approved"
    else "shipped ✓, in review"
    end
  end
end
