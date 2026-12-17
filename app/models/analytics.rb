# Sends product events to PostHog, keyed by User#posthog_distinct_id (the
# database id). Never put names, emails, Slack ids, addresses, phones or
# birthdays in an event: PostHog is a third party and most users are teens.
module Analytics
  # Allowed event names, so a typo doesn't quietly start a new event.
  EVENTS = %w[ signed_up signed_in project_created hackatime_linked hackatime_projects_picked locked_in project_shipped order_placed ].freeze

  def self.track(user, event, properties = {})
    raise ArgumentError, "unknown analytics event #{event}" unless EVENTS.include?(event.to_s)
    return unless user

    begin
      PostHog.capture(distinct_id: user.posthog_distinct_id, event: event.to_s, properties:)
    rescue StandardError => e
      Rails.logger.warn("[posthog] #{e.class}: #{e.message}") # analytics must never break a request
    end
  end
end
