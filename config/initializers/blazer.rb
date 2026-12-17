# Guards on what Blazer's SQL can do, on top of admin-only access:
#
# - a query is one statement that reads: it must start with SELECT, WITH,
#   EXPLAIN, VALUES or TABLE, and can't hold a second statement (a `;` before
#   the end), so nothing like `COMMIT; UPDATE ...` can end the transaction early
#   and write outside it;
# - every query runs in a read-only transaction, so a write fails outright
#   instead of being undone afterwards (Blazer only rolls back by default);
# - queries that name the encrypted personal columns are refused, except to ask
#   whether one is set (`IS NULL` / `IS NOT NULL`), and those columns are masked
#   in any result (a `SELECT *` would otherwise return their ciphertext). Their
#   values are only ever shown on the admin user page.
module RivalBlazerGuard
  HIDDEN_COLUMNS = %w[ address phone_number birthdate hackatime_access_token ].freeze
  HIDDEN_PATTERN = /\b(?:#{HIDDEN_COLUMNS.join("|")})\b(?!\s+IS\s+(?:NOT\s+)?NULL\b)/i
  REFUSAL = "Blazer can't read #{HIDDEN_COLUMNS.to_sentence} (personal details, shown on the admin user page only). You can still ask whether one is set with IS NULL or IS NOT NULL.".freeze
  # Leading whitespace and comments, then a keyword that starts a read.
  READ_START = %r{\A(?:\s+|--[^\n]*(?:\n|\z)|/\*.*?\*/)*(?:select|with|explain|values|table)\b}im
  # Postgres's U&"..." identifiers can spell a column name without its letters.
  ESCAPED_IDENTIFIER = /\bU&"/i
  ONE_STATEMENT = "Blazer runs one statement at a time: remove the ; in the middle.".freeze
  READS_ONLY = "Blazer only reads: start the query with SELECT, WITH, EXPLAIN, VALUES or TABLE.".freeze

  def run_statement(statement, comment, bind_params = [])
    refusal = refusal_for(statement)
    return [ [], [], refusal ] if refusal

    columns, rows, error = super
    hidden = columns.each_index.select { HIDDEN_COLUMNS.include?(columns[it].to_s) }
    rows = rows.map { |row| row.each_with_index.map { |value, i| hidden.include?(i) ? "[hidden]" : value } } if hidden.any?
    [ columns, rows, error ]
  end

  private

  def refusal_for(statement)
    body = statement.strip.delete_suffix(";")
    if body.include?(";") then ONE_STATEMENT
    elsif !body.match?(READ_START) then READS_ONLY
    elsif body.match?(HIDDEN_PATTERN) || body.match?(ESCAPED_IDENTIFIER) then REFUSAL
    end
  end

  def in_transaction
    super do |connection|
      connection.execute("SET TRANSACTION READ ONLY")
      yield connection
    end
  end
end

Blazer::Adapters::SqlAdapter.prepend(RivalBlazerGuard) unless Blazer::Adapters::SqlAdapter.include?(RivalBlazerGuard)
