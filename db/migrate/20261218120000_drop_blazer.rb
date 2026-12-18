# Blazer is removed. Drops its tables (saved queries, audit log, dashboards and
# checks). if_exists, so it's a no-op on a database that never had them.
class DropBlazer < ActiveRecord::Migration[8.1]
  TABLES = %i[ blazer_dashboard_queries blazer_audits blazer_checks blazer_dashboards blazer_queries ].freeze

  def up
    TABLES.each { drop_table it, if_exists: true }
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Blazer was removed; its tables aren't recreated."
  end
end
