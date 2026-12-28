require "net/http"

# Airtable's API, for the one table we write to: Rival's YSWS Project
# Submission (see Unified). The token (AIRTABLE_API_KEY) needs
# data.records:read and data.records:write on that base and nothing else.
# Without it, and always in tests, nothing is sent. After hackclub/wrong-tool.
module Airtable
  API_URL = "https://api.airtable.com/v0".freeze
  DEFAULT_TABLE = "YSWS Project Submission".freeze

  class Error < StandardError; end

  module_function

  def configured? = ENV["AIRTABLE_API_KEY"].present? && base_id.present? && allowed_here?
  def allowed_here? = !Rails.env.test?

  # AIRTABLE_BASE_ID can be just the id or what follows airtable.com/ in the
  # address bar (app.../tbl.../viw...), which names the table too.
  def base_id = ENV["AIRTABLE_BASE_ID"].to_s[/app\w+/]
  def table = ENV["AIRTABLE_TABLE_NAME"].presence || ENV["AIRTABLE_BASE_ID"].to_s[/tbl\w+/] || DEFAULT_TABLE

  # Adds a record, or updates the one with the same value in `merge_on`. The
  # record as Airtable has it now ({ "id", "fields" }, empty fields left out).
  def upsert(fields, merge_on:)
    patch(performUpsert: { fieldsToMergeOn: [ merge_on ] }, typecast: true, records: [ { fields: } ])
  end

  def update(id, fields) = patch(typecast: true, records: [ { id:, fields: } ])

  def patch(body)
    raise Error, "Airtable isn't set up here" unless configured?

    uri = URI("#{API_URL}/#{base_id}/#{ERB::Util.url_encode(table)}")
    request = Net::HTTP::Patch.new(uri, "Authorization" => "Bearer #{ENV.fetch("AIRTABLE_API_KEY")}", "Content-Type" => "application/json")
    request.body = body.to_json
    response = http(request)
    parsed = JSON.parse(response.body.presence || "{}")
    unless response.is_a?(Net::HTTPSuccess)
      # The type only (UNKNOWN_FIELD_NAME, say) and, for that one, the field:
      # other messages can quote what we sent, which is people's details.
      error = parsed["error"]
      type, message = error.is_a?(Hash) ? error.values_at("type", "message") : error
      raise Error, [ "HTTP #{response.code}", type, (message if type == "UNKNOWN_FIELD_NAME") ].compact.join(" ")
    end
    parsed.dig("records", 0) or raise Error, "Airtable sent no record back"
  rescue JSON::ParserError
    raise Error, "Airtable returned invalid JSON"
  end

  def http(request)
    uri = request.uri
    Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 20) { it.request(request) }
  rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError => e
    raise Error, "Couldn't reach Airtable: #{e.class}"
  end
end
