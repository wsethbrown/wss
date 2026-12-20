class Admin::VisitorReport
  attr_reader :rows, :pending, :since, :in_progress

  def initialize(report)
    now = report.as_of
    @since = [ report.since, now - VisitorJourney::RETENTION ].compact.max
    open_visits = VisitorJourney.where(created_at: @since..now).where("created_at > ?", now - 30.days)
    @in_progress = open_visits.pick(Arel.sql("COUNT(*), COUNT(deck_at), COUNT(signup_at), COUNT(checkout_at), COUNT(paid_at)"))
    @pending = @in_progress.first
    query = ApplicationRecord.sanitize_sql_array([ SQL, { since: since, now: now } ])
    @rows = ApplicationRecord.connection.select_all(query, "Visitor conversion").to_a.group_by { |r| r["segment"] }
  end

  # First touches only. A completed cohort has had 30 full days to pay.
  # The longer follow-up uses the same group but requires a full 90 days.
  SQL = <<~SQL.freeze
    WITH visits AS (
      SELECT j.*, p.title, j.created_at + interval '30 days' AS deadline,
             j.created_at + interval '90 days' AS followup
      FROM visitor_journeys j LEFT JOIN presentations p ON p.id = j.presentation_id
      WHERE j.created_at BETWEEN :since AND :now::timestamp - interval '30 days'
    ), outcomes AS (
      SELECT v.*, paid_at <= deadline AS paid, LEAST(paid_at, deadline) AS cutoff,
        EXISTS (
          SELECT 1 FROM societies s JOIN events e ON e.society_id = s.id
          WHERE s.creator_id = v.user_id AND e.tasting_finished_at BETWEEN v.paid_at AND v.followup
          GROUP BY s.id HAVING COUNT(*) >= 2
        ) AS repeated,
        EXISTS (SELECT 1 FROM reviews r WHERE r.user_id = v.user_id
                AND r.created_at BETWEEN v.paid_at AND v.followup) AS reviewed
      FROM visits v
    )
    SELECT segment, label, COUNT(*) AS visitors,
      COUNT(*) FILTER (WHERE signup_at <= cutoff) AS signups,
      COUNT(*) FILTER (WHERE library_at <= cutoff) AS library,
      COUNT(*) FILTER (WHERE deck_at <= cutoff) AS decks,
      COUNT(*) FILTER (WHERE slides_at <= cutoff) AS slides,
      COUNT(*) FILTER (WHERE script_at <= cutoff) AS scripts,
      COUNT(*) FILTER (WHERE pricing_at <= cutoff) AS pricing,
      COUNT(*) FILTER (WHERE checkout_at <= cutoff) AS checkouts,
      COUNT(*) FILTER (WHERE paid) AS members,
      COUNT(*) FILTER (WHERE paid AND followup <= :now) AS mature,
      COUNT(*) FILTER (WHERE paid AND followup <= :now AND repeated) AS repeats,
      COUNT(*) FILTER (WHERE paid AND followup <= :now AND reviewed) AS reviewers
    FROM outcomes CROSS JOIN LATERAL (VALUES
      ('Overall', 'All visits'), ('Source', source), ('Device', device), ('Entry page', landing),
      ('First deck', CASE WHEN deck_at <= cutoff THEN COALESCE(title, 'Unavailable deck') END),
      ('Script', CASE WHEN script_at <= cutoff THEN 'Read preview' WHEN deck_at <= cutoff THEN 'No script preview' END),
      ('Plan', CASE WHEN paid THEN COALESCE(plan, 'Unknown') END)
    ) AS categories(segment, label)
    WHERE label IS NOT NULL GROUP BY segment, label ORDER BY visitors DESC, label
  SQL
end
