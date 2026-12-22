require "test_helper"

class UserTest < ActiveSupport::TestCase
  teardown { ENV.delete("ADMIN_IDS") }

  test "first sign in creates the user from the claims" do
    user = User.sign_in_from_claims!(
      "sub" => "ident!new", "email" => "new@example.com", "email_verified" => true,
      "given_name" => "Ada", "family_name" => "Lovelace", "nickname" => "Ada",
      "slack_id" => "U123", "verification_status" => "verified", "ysws_eligible" => true,
      "iss" => "ignored", "aud" => "ignored"
    )

    assert user.persisted?
    assert_equal [ "ident!new", "new@example.com", true, "Ada", "Lovelace", "U123", "verified", true ],
                 user.values_at(:hca_id, :email, :email_verified, :first_name, :last_name, :slack_id, :verification_status, :ysws_eligible)
    assert_equal "Ada Lovelace", user.name
    assert_equal [], user.granted_roles
    assert_in_delta Time.current, user.last_signed_in_at, 5
  end

  test "later sign ins update the same user without blanking missing claims" do
    user = users(:fiona)

    assert_no_difference -> { User.count } do
      User.sign_in_from_claims!("sub" => "ident!fiona", "email" => "fiona@new.example", "slack_id" => nil)
    end

    user.reload
    assert_equal "fiona@new.example", user.email
    assert_equal "Hackworth", user.last_name
    assert user.ysws_eligible
  end

  test "ysws_ineligible? is true only when Hack Club Auth has ruled them out" do
    cases = {
      [ "ineligible", false ] => true,   # verification said no
      [ "verified", false ] => true,     # verified, but not eligible (over 18)
      [ "verified", true ] => false,
      [ "pending", false ] => false,     # not decided yet: nothing's known
      [ "needs_submission", false ] => false,
      [ nil, false ] => false            # no claim stored: not ineligible
    }
    cases.each do |(status, eligible), expected|
      assert_equal expected, User.new(verification_status: status, ysws_eligible: eligible).ysws_ineligible?,
                   "#{status.inspect} / eligible #{eligible}"
    end
  end

  test "sign in stores the address claim, encrypted, and keeps it when a later sign in has none" do
    claim = { "street_address" => " 15 Falls Road\nFlat 2 ", "locality" => "Shelburne", "region" => "VT",
              "postal_code" => "05482", "country" => "US", "bogus" => "x", "region2" => "" }
    user = User.sign_in_from_claims!("sub" => "ident!addr", "address" => claim)

    assert_equal %w[ street_address locality region postal_code country ], user.reload.address.keys
    assert_equal "15 Falls Road\nFlat 2", user.address["street_address"]
    assert_equal [ "15 Falls Road\nFlat 2", "Shelburne VT 05482", "US" ], user.address_lines
    assert_no_match(/Falls Road/, User.connection.select_value("SELECT address FROM users WHERE id = #{user.id}"))

    User.sign_in_from_claims!("sub" => "ident!addr")
    User.sign_in_from_claims!("sub" => "ident!addr", "address" => {})
    User.sign_in_from_claims!("sub" => "ident!addr", "address" => "not json")
    assert_equal "Shelburne", user.reload.address["locality"]
  end

  test "address_from accepts a JSON string and rejects junk" do
    assert_equal({ "locality" => "X" }, User.address_from('{"locality":" X "}'))
    assert_nil User.address_from(nil)
    assert_nil User.address_from([ 1 ])
  end

  test "ADMIN_IDS grants admin on sign in" do
    ENV["ADMIN_IDS"] = "ident!x, ident!fiona"

    assert User.sign_in_from_claims!("sub" => "ident!fiona").admin?
    assert_not User.sign_in_from_claims!("sub" => "ident!someone").admin?
  end

  test "roles" do
    assert users(:boss).admin?
    assert_not users(:fiona).admin?
    assert_equal [ users(:boss) ], User.admins.to_a

    users(:fiona).grant_role!(:admin)
    users(:fiona).grant_role!(:admin)
    assert_equal [ "admin" ], users(:fiona).reload.granted_roles
  end

  test "only known roles can be granted" do
    user = users(:fiona)
    user.granted_roles = [ "superuser" ]

    assert_not user.valid?
    assert_includes user.errors[:granted_roles].first, "superuser"
  end

  test "hca_id is required and unique" do
    assert_not User.new.valid?
    assert_raises(ActiveRecord::RecordInvalid) { User.create!(hca_id: "ident!fiona") }
  end

  test "sign in stores the phone and birthday, encrypted, and keeps them when a later sign in has none" do
    user = User.sign_in_from_claims!("sub" => "ident!contact", "phone_number" => " +1 555 0100 ", "birthdate" => "2009-03-04")
    assert_equal "+1 555 0100", user.reload.phone_number
    assert_equal Date.new(2009, 3, 4), user.birthday
    raw = User.connection.select_one("SELECT phone_number, birthdate FROM users WHERE id = #{user.id}")
    assert_no_match(/555|2009/, raw.values.join)

    User.sign_in_from_claims!("sub" => "ident!contact", "phone_number" => "", "birthdate" => nil)
    assert_equal [ "+1 555 0100", Date.new(2009, 3, 4) ], [ user.reload.phone_number, user.birthday ]
  end

  test "a birthdate that isn't a real date, or a huge phone number, is cleaned up" do
    user = User.sign_in_from_claims!("sub" => "ident!junk", "phone_number" => "9" * 100, "birthdate" => "not-a-date")
    assert_equal User::PHONE_MAX, user.phone_number.size
    assert_nil user.birthday
    assert_nil User.birthdate_from("2009-02-30")
  end
end
