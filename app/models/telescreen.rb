require "net/http"

# Client for Telescreen's Primary Reviews API, where Hack Club's Fraud Squad
# checks ships (https://telescreen.hackclub.com). ROBERT_API_KEY belongs to
# one event, Rival's, and there's no test copy of it: whatever is sent lands in
# the Fraud Squad's real queue. So outside production nothing is sent, or even
# read, unless TELESCREEN_ALLOW_DEV=1 in development, and never in tests.
module Telescreen
  API_URL = "https://telescreen.hackclub.com/api/v1/ysws".freeze
  # Asks for the behaviour every request gets from this date on.
  VERSION = "2026-12-29".freeze
  PAGE_SIZE = 100 # their maximum
  MAX_PAGES = 50
  # The key of the event's review field for hours to take off (type hours,
  # role deflationHours).
  DEDUCTION_FIELD = "deflateHours".freeze
  PASSES = %w[ pass pass_with_deduction could_not_review ].freeze

  # Anything that went wrong; trying again later may work.
  class Error < StandardError; end
  # They understood and said no; sending the same again won't change that.
  class Refused < Error; end

  # A project as Telescreen has it now.
  Project = Data.define(:id, :state, :result, :outcome, :note, :deduction_seconds, :decided_at) do
    # What it means for the ship. Anything we don't recognise is :waiting, so
    # a surprise never lets a ship through or turns one down. An open case
    # (pending_rejection) isn't a rejection yet. could_not_review counts as
    # :passed because it's our call now, and FRAUD_RESULTS tells reviewers.
    def verdict
      case state
      when "withdrawn" then :withdrawn
      when "decided"
        if outcome == "rejected" || result == "fraud" then :rejected
        elsif PASSES.include?(result) then :passed
        else :waiting
        end
      when "awaiting_review" then PASSES.include?(result) ? :passed : :waiting
      else :waiting
      end
    end
  end

  module_function

  def configured? = ENV["ROBERT_API_KEY"].present? && allowed_here?
  def allowed_here? = Rails.env.production? || (Rails.env.development? && ENV["TELESCREEN_ALLOW_DEV"] == "1")

  # Fraud reviewers' notes can hold confidential details about people, meant
  # for HQ only, unless Shared justification is on in the event's settings:
  # then we only get a version that's fine for our reviewers. The API doesn't
  # say which it is, so notes aren't even kept until we're told it's on.
  def shared_notes? = ENV["ROBERT_SHARED_JUSTIFICATION"] == "1"

  # Puts a ship in the Fraud Squad's queue; their id for it. Safe to repeat:
  # the same external id gets the same project back.
  def submit(ship)
    body = post("/projects",
      externalId: external_id(ship),
      name: ship.name,
      kind: "hackatime",
      codeUrl: ship.repo_url,
      demoUrl: ship.demo_url,
      submitter: { hackatimeId: ship.user.hackatime_uid&.to_i, slackId: ship.user.slack_id.presence }.compact,
      hackatimeProjects: ship.hackatime_projects,
      # Only the time the ship was made in, however late it's reviewed.
      window: { start: Hackatime::START_DATE.beginning_of_day.utc.iso8601, end: ship.created_at.utc.iso8601 })
    body["id"].presence or raise Error, "Telescreen didn't give the project an id"
  end

  # Ours for a ship. A withdrawn one can't be used again, so the next try gets
  # its own. Development has its own too: its ship 5 isn't production's.
  def external_id(ship)
    tries = ship.reviews.where(action: "fraud_withdrawn").count + 1
    [ Rails.env.production? ? "rival-ship" : "rival-dev-ship", ship.id, (tries if tries > 1) ].compact.join("-")
  end

  def project(id) = parse(get("/projects/#{ERB::Util.url_encode(id)}")["project"])

  # Every project without a final decision, a page at a time.
  def open_projects
    %w[ awaiting_review pending_rejection ].flat_map do |state|
      found = []
      MAX_PAGES.times do |page|
        body = get("/projects", state:, limit: PAGE_SIZE, offset: page * PAGE_SIZE)
        projects = Array(body["projects"])
        found.concat(projects.map { parse(it) })
        break if projects.empty? || (page + 1) * PAGE_SIZE >= body["total"].to_i
      end
      found
    end
  end

  # Our own decision on a project they've finished with, which closes it there.
  def record_outcome(id, status, reason: nil)
    post("/projects/#{ERB::Util.url_encode(id)}/outcome", **{ status:, reason: }.compact)
  end

  # Whether a webhook really came from Telescreen: signed over the raw body
  # with ROBERT_WEBHOOK_SECRET, in the last five minutes. No secret, no entry.
  def valid_signature?(body:, timestamp:, signature:)
    secret = ENV["ROBERT_WEBHOOK_SECRET"]
    return false if secret.blank? || !timestamp.to_s.match?(/\A\d{1,12}\z/)
    return false if (Time.current.to_i - timestamp.to_i).abs > 5.minutes

    expected = "sha256=#{OpenSSL::HMAC.hexdigest("SHA256", secret, "#{timestamp}.#{body}")}"
    ActiveSupport::SecurityUtils.secure_compare(expected, signature.to_s)
  end

  def parse(project)
    raise Error, "Telescreen sent a project we can't read" unless project.is_a?(Hash) && project["id"].present?

    review = project["review"] || {}
    Project.new(
      id: project["id"], state: project["state"], result: review["result"], outcome: project.dig("outcome", "status"),
      note: (review["note"].presence if shared_notes?),
      deduction_seconds: deduction_seconds(review.dig("fields", DEDUCTION_FIELD)),
      decided_at: Time.zone.parse((review["at"] || project.dig("outcome", "at")).to_s))
  rescue ArgumentError, TypeError
    raise Error, "Telescreen sent a project we can't read"
  end

  # Hours as they typed them, or nil if they left it blank. Capped, so a typo
  # can't overflow the column.
  def deduction_seconds(hours)
    hours = Float(hours.to_s, exception: false)
    (hours.clamp(0, 10_000) * 3600).round if hours&.finite?
  end

  def get(path, **query)
    uri = URI("#{API_URL}#{path}")
    uri.query = URI.encode_www_form(query) if query.any?
    call(Net::HTTP::Get.new(uri))
  end

  def post(path, **body)
    request = Net::HTTP::Post.new(URI("#{API_URL}#{path}"), "Content-Type" => "application/json")
    request.body = body.to_json
    call(request)
  end

  def call(request)
    raise Error, "Telescreen isn't set up here" unless configured?

    request["Authorization"] = "Bearer #{ENV.fetch("ROBERT_API_KEY")}"
    request["Accept"] = "application/json"
    request["Robert-Version"] = VERSION
    response = http(request)
    body = JSON.parse(response.body.presence || "{}")
    return body if response.is_a?(Net::HTTPSuccess)

    message = "#{body["message"].to_s.truncate(300)} (HTTP #{response.code})"
    raise %w[ 400 404 409 422 ].include?(response.code) ? Refused : Error, message
  rescue JSON::ParserError
    raise Error, "Telescreen returned invalid JSON (HTTP #{response.code})"
  end

  def http(request)
    uri = request.uri
    Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 20) { it.request(request) }
  rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError => e
    raise Error, "Couldn't reach Telescreen: #{e.class}"
  end
end
