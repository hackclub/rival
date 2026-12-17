# PostHog: product events (see Analytics) plus unhandled exceptions and failed
# background jobs, so errors show up next to the funnel. Events come from the
# server, and from the browser via app/views/layouts/_posthog.html.erb.
#
# Without POSTHOG_PROJECT_TOKEN (dev, test, or prod before it's set) the SDK is
# never started and every call is a no-op. Events are queued and sent in
# batches from a background thread, so a request never waits on PostHog.

PostHog::Rails.configure do |config|
  config.auto_capture_exceptions = true      # unhandled controller errors and Rails.error reports
  config.report_rescued_exceptions = true    # errors Rails rescues and renders as 404/500 pages
  config.auto_instrument_active_job = true   # failed jobs (shoutouts, syncs, Slack joins)
  config.capture_user_context = true         # tag errors with the signed-in user's id
  config.current_user_method = :current_user
  config.user_id_method = :posthog_distinct_id
end

token = ENV["POSTHOG_PROJECT_TOKEN"]&.strip

# Read by the browser snippet (app/views/layouts/_posthog.html.erb) and PosthogSessionCookie.
# Never in tests, so test pages don't load PostHog.
browser = token.present? && !Rails.env.test?
Rails.application.config.x.posthog_token = browser ? token : nil
Rails.application.config.x.posthog_host = ENV["POSTHOG_HOST"].presence || "https://us.i.posthog.com"

if token.present?
  PostHog.init do |config|
    config.api_key = token
    config.host = Rails.application.config.x.posthog_host
    config.test_mode = true if Rails.env.test? # records events in memory instead of sending
    config.on_error = proc { |status, message| Rails.logger.warn("[posthog] #{status} #{message}") }
    # A development machine shares the project with production, so say where each event came from.
    config.before_send = ->(event) do
      event[:properties] = (event[:properties] || {}).merge("environment" => Rails.env.to_s)
      event
    end
  end
end
