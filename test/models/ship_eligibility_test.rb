require "test_helper"

class ShipEligibilityTest < ActiveSupport::TestCase
  test "someone Hack Club Auth has ruled out can't ship, and no one is asked about Hackatime first" do
    user = users(:fiona)
    user.update_columns(verification_status: "verified", ysws_eligible: false)

    assert_no_difference -> { Ship.count } do
      error = assert_raises(Ship::NotShippable) { Ship.ship!(projects(:knight_rider)) }
      assert_equal Ship::INELIGIBLE, error.message
    end
  end

  test "an ineligible maker's project lists eligibility as the thing left to do" do
    users(:fiona).update_columns(verification_status: "ineligible")
    requirements = projects(:knight_rider).reload.ship_requirements

    assert_equal [ :eligible ], requirements.reject(&:met).map(&:key) & [ :eligible ]
    assert_not projects(:knight_rider).ready_to_ship?
  end

  test "an eligible or not-yet-verified maker has that requirement met" do
    [ [ "verified", true ], [ "pending", false ], [ nil, false ] ].each do |status, eligible|
      users(:fiona).update_columns(verification_status: status, ysws_eligible: eligible)
      requirement = projects(:knight_rider).reload.ship_requirements.find { it.key == :eligible }
      assert requirement.met, "#{status.inspect} / #{eligible}"
    end
  end
end
