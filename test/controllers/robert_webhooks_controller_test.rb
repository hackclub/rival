require "test_helper"

class RobertWebhooksControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @ship = Ship.create!(user: users(:fiona), name: "Knight Rider", description: "d", repo_url: "https://github.com/x/y",
                         demo_url: "https://example.com", hackatime_projects: [ "a" ], hackatime_seconds: 60,
                         status: "fraud_review", fraud_sent_at: Time.current, telescreen_project_id: "tele-1")
  end

  test "a signed decision makes us ask Telescreen, whose answer is what counts" do
    project = telescreen_project(state: "decided", result: "fraud", outcome: "rejected")
    stub_telescreen(->(*) { [ 200, { project: } ] }) do |requests|
      perform_enqueued_jobs do
        deliver event: "outcome.set", projectId: "tele-1", outcome: { status: "approved", reason: "secret intel" }
      end
      assert_response :no_content
      assert_equal [ "GET", "/projects/tele-1", nil ], requests.sole
    end
    assert @ship.reload.rejected?
  end

  test "pings and projects we don't know are fine, and do nothing" do
    stub_telescreen do
      assert_no_enqueued_jobs do
        deliver event: "ping"
        assert_response :no_content
        deliver event: "outcome.set", projectId: "someone-elses"
        assert_response :no_content
        deliver event: "something.new", projectId: "tele-1"
        assert_response :no_content
        deliver [ 1 ]
        assert_response :bad_request
      end
    end
  end

  test "anything not signed by Telescreen just now is refused" do
    payload = { event: "outcome.set", projectId: "tele-1" }
    assert_no_enqueued_jobs do
      stub_telescreen do
        [ { secret: "whsec_wrong" }, { at: 6.minutes.ago }, { at: 6.minutes.from_now }, { signature: "" }, { signature: nil }, { timestamp: "soon" } ].each do |options|
          deliver payload, **options
          assert_response :unauthorized, options.inspect
        end
        post robert_webhook_path, params: payload, as: :json
        assert_response :unauthorized
      end
      stub_telescreen(env: { "ROBERT_WEBHOOK_SECRET" => nil }) do
        deliver payload, secret: ""
        assert_response :unauthorized, "no secret means closed, not open"
      end
    end
  end

  test "the reason in a decision never reaches the logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_not_includes filter.filter({ "outcome" => { "reason" => "secret intel" } }).to_s, "secret"
  end

  private

  def deliver(payload = nil, secret: "whsec_test", at: Time.current, timestamp: at.to_i.to_s, signature: :valid, **rest)
    body = (payload || rest).to_json
    signature = "sha256=#{OpenSSL::HMAC.hexdigest("SHA256", secret, "#{timestamp}.#{body}")}" if signature == :valid
    post robert_webhook_path, params: body, headers: {
      "Content-Type" => "application/json", "X-Robert-Timestamp" => timestamp, "X-Robert-Signature" => signature
    }.compact
  end
end
