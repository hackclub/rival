# The queries behind "who should I DM": one for each place people drop out of
# the sign in -> project -> Hackatime -> coding funnel. Seeded once so they're
# there on deploy; edit them in Blazer afterwards (a rerun leaves existing ones).
class SeedBlazerDmQueries < ActiveRecord::Migration[8.1]
  # Shared by the DM lists: who they are on Slack (never real names or emails)
  # and a link that opens their DM. Admins and flagged accounts are left out.
  PERSON = <<~SQL.squish
    u.id AS user_id,
    u.slack_display_name,
    u.slack_id,
    CASE WHEN u.slack_id IS NOT NULL THEN 'https://hackclub.slack.com/team/' || u.slack_id END AS dm_link,
    u.created_at AS signed_up,
    u.last_signed_in_at
  SQL
  WHO = "NOT (u.granted_roles @> ARRAY['admin']::varchar[]) AND u.hackatime_trust_level IS DISTINCT FROM 'red'".freeze
  LINKED = "(u.hackatime_uid IS NOT NULL AND u.hackatime_access_token IS NOT NULL)".freeze

  QUERIES = {
    "DM 1: signed in, no project yet" => [
      "Signed in but never made a project (the biggest drop after signing in). Newest first: the ones who signed up recently are most likely to still reply. finished_tour says whether they got through Mr. P's tour.",
      <<~SQL
        SELECT #{PERSON},
               ROUND(EXTRACT(EPOCH FROM now() - u.created_at) / 86400.0, 1) AS days_since_signup,
               (u.onboarding_finished_at IS NOT NULL) AS finished_tour
        FROM users u
        WHERE #{WHO}
          AND NOT EXISTS (SELECT 1 FROM projects p WHERE p.user_id = u.id)
        ORDER BY u.created_at DESC
      SQL
    ],
    "DM 2: project made, Hackatime not linked" => [
      "Has a project but hasn't linked Hackatime, so no hours can count. Ask if the link button confused them.",
      <<~SQL
        SELECT #{PERSON},
               string_agg(p.name, ', ' ORDER BY p.created_at) AS projects,
               MIN(p.created_at) AS first_project_at
        FROM users u
        JOIN projects p ON p.user_id = u.id
        WHERE #{WHO} AND NOT #{LINKED}
        GROUP BY u.id
        ORDER BY MIN(p.created_at) DESC
      SQL
    ],
    "DM 3: Hackatime linked, no Hackatime projects picked" => [
      "Linked Hackatime but none of their projects has any Hackatime projects picked, so nothing they code counts. The biggest drop in the funnel. days_since_linking is how long they've been stuck.",
      <<~SQL
        SELECT #{PERSON},
               string_agg(p.name, ', ' ORDER BY p.created_at) AS projects,
               u.hackatime_linked_at,
               ROUND(EXTRACT(EPOCH FROM now() - u.hackatime_linked_at) / 86400.0, 1) AS days_since_linking
        FROM users u
        JOIN projects p ON p.user_id = u.id
        WHERE #{WHO} AND #{LINKED}
        GROUP BY u.id
        HAVING bool_and(cardinality(p.hackatime_projects) = 0)
        ORDER BY u.hackatime_linked_at DESC NULLS LAST
      SQL
    ],
    "DM 4: Hackatime projects picked, no coding yet" => [
      "Picked Hackatime projects but no day of 15+ minutes on them yet. Probably set up but not started, or coding under a different Hackatime project name. best_day_minutes is their best day so far.",
      <<~SQL
        SELECT #{PERSON},
               string_agg(DISTINCT p.name, ', ') AS projects,
               ROUND(COALESCE((SELECT MAX(d.seconds) FROM daily_activities d WHERE d.user_id = u.id), 0) / 60.0) AS best_day_minutes
        FROM users u
        JOIN projects p ON p.user_id = u.id AND cardinality(p.hackatime_projects) > 0
        WHERE #{WHO}
          AND NOT EXISTS (SELECT 1 FROM daily_activities d WHERE d.user_id = u.id AND d.seconds >= 900)
        GROUP BY u.id
        ORDER BY u.created_at DESC
      SQL
    ],
    "DM 5: coded before, gone quiet" => [
      "Had at least one 15-minute day but nothing counted in the last 3 days. Good for a nudge before the streak is forgotten. Longest streaks first.",
      <<~SQL
        SELECT #{PERSON},
               MAX(d.day) FILTER (WHERE d.seconds >= 900) AS last_counted_day,
               COUNT(*) FILTER (WHERE d.seconds >= 900) AS counted_days,
               ROUND(SUM(d.seconds) / 3600.0, 1) AS hours,
               u.longest_streak_days
        FROM users u
        JOIN daily_activities d ON d.user_id = u.id
        WHERE #{WHO}
        GROUP BY u.id
        HAVING COUNT(*) FILTER (WHERE d.seconds >= 900) > 0
           AND MAX(d.day) FILTER (WHERE d.seconds >= 900) < current_date - 3
        ORDER BY u.longest_streak_days DESC, hours DESC
      SQL
    ],
    "Funnel: sign in to shipping" => [
      "The stats page's funnel as a query, so you can see the same numbers next to the DM lists.",
      <<~SQL
        SELECT stage, people FROM (
          SELECT 1 AS n, 'Signed in' AS stage, COUNT(*) AS people FROM users
          UNION ALL SELECT 2, 'Made a project', COUNT(DISTINCT user_id) FROM projects
          UNION ALL SELECT 3, 'Linked Hackatime', COUNT(*) FROM users WHERE hackatime_uid IS NOT NULL AND hackatime_access_token IS NOT NULL
          UNION ALL SELECT 4, 'Picked Hackatime projects', COUNT(DISTINCT user_id) FROM projects WHERE cardinality(hackatime_projects) > 0
          UNION ALL SELECT 5, 'Coded 15 minutes', COUNT(DISTINCT user_id) FROM daily_activities WHERE seconds >= 900
          UNION ALL SELECT 6, 'Shipped', COUNT(DISTINCT user_id) FROM ships
        ) f ORDER BY n
      SQL
    ]
  }.freeze

  def up
    QUERIES.each do |name, (description, statement)|
      next if Blazer::Query.exists?(name:)

      Blazer::Query.create!(name:, description:, statement: statement.strip, data_source: "main", status: "active")
    end
  end

  def down
    Blazer::Query.where(name: QUERIES.keys).delete_all
  end
end
