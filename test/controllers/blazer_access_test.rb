require "test_helper"

class BlazerAccessTest < ActionDispatch::IntegrationTest
  def run_query(sql) = Blazer::RunStatement.new.perform(Blazer::Statement.new(sql, "main"))

  test "Blazer is hidden from signed out people and non-admins, and open to admins" do
    [ "/admin/blazer", "/admin/blazer/queries/new", "/admin/blazer/queries/run" ].each do |path|
      get path
      assert_response :not_found, "signed out: #{path}"
    end
    post "/admin/blazer/queries/run", params: { statement: "SELECT 1" }
    assert_response :not_found

    sign_in_as sub: users(:fiona).hca_id
    [ "/admin/blazer", "/admin/blazer/queries/new" ].each do |path|
      get path
      assert_response :not_found, "non-admin: #{path}"
    end
    post "/admin/blazer/queries/run", params: { statement: "SELECT email FROM users" }
    assert_response :not_found

    sign_in_as sub: users(:boss).hca_id
    get admin_root_path # before Blazer: after an engine request the test's path helpers keep its prefix
    assert_select "a[href^='/admin/blazer']"
    get "/admin/blazer"
    assert_response :success
  end

  test "queries are read-only: a write is refused and changes nothing" do
    fiona = users(:fiona)
    # Gets past the statement check (it starts with WITH), so the transaction stops it.
    assert_match(/read-only transaction/, run_query("WITH x AS (UPDATE users SET pawns = 999 WHERE id = #{fiona.id} RETURNING id) SELECT * FROM x").error)
    assert_equal 0, fiona.reload.pawns
    assert_equal [ [ 1 ] ], run_query("SELECT 1 AS ok").rows
  end

  test "only one reading statement runs, so nothing can end the transaction early and write" do
    fiona = users(:fiona)
    [ "COMMIT; UPDATE users SET pawns = 999 WHERE id = #{fiona.id}",
      "SET TRANSACTION READ WRITE; UPDATE users SET pawns = 999",
      "SELECT 1; UPDATE users SET pawns = 999",
      "DO $$ BEGIN UPDATE users SET pawns = 999; END $$" ].each do |sql|
      assert_match(/one statement/, run_query(sql).error, sql)
    end
    [ "COMMIT", "UPDATE users SET pawns = 999", "COPY users TO STDOUT", "SET statement_timeout = 0", "CALL anything()" ].each do |sql|
      assert_match(/only reads/, run_query(sql).error, sql)
    end
    assert_match(/read-only transaction/, run_query("WITH x AS (UPDATE users SET pawns = 999 RETURNING id) SELECT * FROM x").error)
    assert_equal 0, fiona.reload.pawns

    [ "SELECT 1;", "-- why\n/* the\nnote */ select 1", "WITH a AS (SELECT 1 AS n) SELECT n FROM a", "EXPLAIN SELECT 1" ].each do |sql|
      assert_nil run_query(sql).error, sql
    end
  end

  test "the encrypted personal columns can't be read, only checked for" do
    fiona = users(:fiona)
    fiona.update!(phone_number: "+1 555 0100", birthdate: "2010-04-01", address: { "street_address" => "1 Secret Lane" })

    [ "SELECT phone_number FROM users", "SELECT u.address AS a FROM users u", %(SELECT "birthdate" FROM users),
      "SELECT length(hackatime_access_token) FROM users", "SELECT id FROM users WHERE birthdate = 'x' OR birthdate IS NULL",
      "SELECT 1 /* address */", %q(SELECT U&"addr\0065ss" AS x FROM users) ].each do |sql|
      assert_match(/can't read/, run_query(sql).error, sql)
    end

    checked = run_query("SELECT id FROM users WHERE phone_number IS NOT NULL AND birthdate IS NOT NULL")
    assert_nil checked.error
    assert_equal [ [ fiona.id ] ], checked.rows

    everything = run_query("SELECT * FROM users WHERE id = #{fiona.id}")
    assert_nil everything.error
    row = everything.columns.zip(everything.rows.first).to_h
    assert_equal "[hidden]", row["phone_number"]
    assert_equal "[hidden]", row["birthdate"]
    assert_equal "[hidden]", row["address"]
    assert_no_match(/555|2010|Secret/, everything.rows.flatten.join)
    assert_equal "fiona@example.com", row["email"]
  end

  test "Blazer's saved queries and audit log live in the app's database" do
    assert_equal ActiveRecord::Base.connection_pool.db_config.database, Blazer::Query.connection_pool.db_config.database
  end
end
