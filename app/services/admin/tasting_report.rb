# Each row starts its own clock. Select firsts across the entire history
# BEFORE filtering by date so a renewal never becomes a new subscriber.
class Admin::TastingReport
  PERIODS = { "90" => "90 days", "365" => "1 year", "all" => "All time" }.freeze

  Result = Data.define(:converted, :eligible, :pending) do
    def percent
      (100.0 * converted / eligible).round(1) if eligible.positive?
    end
  end

  EMPTY = Result.new(0, 0, 0)

  attr_reader :period, :since, :as_of

  def initialize(period: nil, as_of: Time.current)
    @period = PERIODS.key?(period) ? period : "90"
    @as_of = as_of
    @since = @as_of - @period.to_i.days unless @period == "all"
  end

  def [](key)
    results.fetch([ key.to_s, nil ], EMPTY)
  end

  # The current catalog is deliberately independent of the reporting period.
  # A written recommendation with no bottle ID cannot populate the pour list.
  def decks
    @decks ||= Presentation.published.left_joins(:presentation_bottles)
      .group("presentations.id").order(:title)
      .pluck(:id, :title, Arel.sql("COUNT(presentation_bottles.id)"), Arel.sql("COUNT(presentation_bottles.bottle_id)"),
             Arel.sql("COUNT(*) FILTER (WHERE presentation_bottles.flexible AND presentation_bottles.bottle_id IS NULL)"))
      .map do |id, title, total, linked, flexible|
        { id: id, title: title, total: total - flexible, flexible: flexible, linked: linked, result: results.fetch([ "purchase", id ], EMPTY) }
      end.sort_by { |deck| -deck[:result].eligible }
  end

  private

  def results
    @results ||= begin
      query = ApplicationRecord.sanitize_sql_array([ SQL, { since: since, now: as_of, welcome: CreditTransaction::WELCOME_DESCRIPTION } ])
      ApplicationRecord.connection.select_all(query, "Tasting report").to_h do |row|
        [ [ row["step"], row["deck_id"] ], Result.new(row["converted"], row["eligible"], row["pending"]) ]
      end
    end
  end

  # A subscription_created webhook may precede payment. Use the automatic
  # welcome grant instead. This intentionally omits plans without credits,
  # manual backfills and accounts without a recorded welcome.
  SQL = <<~SQL.freeze
    WITH accounts AS (
      SELECT id, created_at FROM users WHERE admin_role = 'none'
    ), welcomes AS (
      SELECT c.user_id, MIN(c.created_at) AS joined_at
      FROM credit_transactions c JOIN accounts a ON a.id = c.user_id
      WHERE c.transaction_type = 'granted' AND c.amount > 0 AND c.description = :welcome
      GROUP BY c.user_id
    ), societies_started AS (
      SELECT creator_id, MIN(created_at) AS started_at FROM societies GROUP BY creator_id
    ), purchases AS (
      SELECT p.user_id, p.presentation_id, p.purchase_type,
             COALESCE(p.purchased_at, p.created_at) AS bought_at
      FROM user_presentations p JOIN accounts a ON a.id = p.user_id
      WHERE p.purchase_type = 'credit' OR (p.purchase_type = 'direct' AND p.purchase_price > 0)
    ), scheduled AS (
      SELECT p.*, (
        SELECT MIN(e.created_at) FROM events e
        WHERE e.organizer_id = p.user_id AND e.presentation_id = p.presentation_id
          AND e.created_at >= p.bought_at
      ) AS booked_at
      FROM purchases p
    ), first_credit AS (
      SELECT DISTINCT ON (s.user_id) s.*
      FROM scheduled s JOIN welcomes w ON w.user_id = s.user_id
      WHERE s.purchase_type = 'credit' AND s.bought_at >= w.joined_at
      ORDER BY s.user_id, s.bought_at, s.presentation_id
    ), invites AS (
      SELECT n.user_id, e.id AS event_id, MIN(n.created_at) AS sent_at,
             LEAST(e.start_time, e.tasting_finished_at) AS closes_at
      FROM notifications n JOIN events e ON e.id = n.notifiable_id
      WHERE n.notifiable_type = 'Event' AND n.action = 'event_created' AND n.user_id <> e.organizer_id
      GROUP BY n.user_id, e.id
    ), finished AS (
      SELECT id, society_id, LEAST(start_time, tasting_finished_at) AS opened_at, tasting_finished_at AS done_at,
             LEAD(tasting_finished_at) OVER nights AS next_at, ROW_NUMBER() OVER nights AS sequence
      FROM events WHERE tasting_finished_at <= :now
      WINDOW nights AS (PARTITION BY society_id ORDER BY tasting_finished_at, id)
    ), member_firsts AS (
      SELECT DISTINCT ON (w.user_id) w.user_id, f.done_at, f.next_at
      FROM welcomes w JOIN societies s ON s.creator_id = w.user_id
      JOIN finished f ON f.society_id = s.id AND f.sequence = 1
      WHERE f.done_at >= w.joined_at
      ORDER BY w.user_id, f.done_at, f.id
    ), event_reviews AS (
      SELECT f.id, f.done_at, MIN(r.created_at) AS rated_at,
             MIN(r.created_at) FILTER (WHERE CONCAT_WS(' ', r.notes, r.nose, r.palate, r.finish, r.body_notes)
                                       ~ '\\S') AS written_at
      FROM finished f LEFT JOIN reviews r ON r.event_id = f.id AND r.created_at >= f.opened_at
      GROUP BY f.id, f.done_at
    ), observations(step, deck_id, started, deadline, achieved) AS (
      SELECT 'signup', NULL::bigint, a.created_at, a.created_at + interval '30 days', w.joined_at
      FROM accounts a LEFT JOIN welcomes w ON w.user_id = a.id
      UNION ALL
      SELECT 'chosen_30', NULL, w.joined_at, w.joined_at + interval '30 days', f.bought_at
      FROM welcomes w LEFT JOIN first_credit f ON f.user_id = w.user_id
      UNION ALL
      SELECT 'scheduled_30', NULL, w.joined_at, w.joined_at + interval '30 days', f.booked_at
      FROM welcomes w LEFT JOIN first_credit f ON f.user_id = w.user_id
      UNION ALL
      SELECT 'society', NULL, w.joined_at, w.joined_at + interval '7 days', s.started_at
      FROM welcomes w LEFT JOIN societies_started s ON s.creator_id = w.user_id
      WHERE s.started_at IS NULL OR s.started_at >= w.joined_at
      UNION ALL
      SELECT 'redeem', NULL, s.started_at, s.started_at + interval '7 days', f.bought_at
      FROM welcomes w JOIN societies_started s ON s.creator_id = w.user_id
      LEFT JOIN first_credit f ON f.user_id = w.user_id
      WHERE s.started_at >= w.joined_at AND (f.bought_at IS NULL OR f.bought_at >= s.started_at)
      UNION ALL
      SELECT 'first_deck', NULL, bought_at, bought_at + interval '7 days', booked_at FROM first_credit
      UNION ALL
      SELECT 'purchase', presentation_id, bought_at, bought_at + interval '7 days', booked_at FROM scheduled
      UNION ALL
      SELECT 'reply', NULL, i.sent_at, i.closes_at, r.created_at
      FROM invites i LEFT JOIN event_rsvps r ON r.user_id = i.user_id AND r.event_id = i.event_id AND r.created_at < i.closes_at
      WHERE i.sent_at < i.closes_at
      UNION ALL
      SELECT 'review', NULL, done_at, done_at + interval '7 days', rated_at FROM event_reviews
      UNION ALL
      SELECT 'written', NULL, done_at, done_at + interval '7 days', written_at FROM event_reviews
      UNION ALL
      SELECT 'member_repeat', NULL, done_at, done_at + interval '60 days', next_at FROM member_firsts
      UNION ALL
      SELECT 'repeat', NULL, done_at, done_at + interval '60 days', next_at FROM finished WHERE sequence = 1
    )
    SELECT step, deck_id,
           COUNT(*) FILTER (WHERE deadline <= :now AND achieved <= deadline AND
              (achieved >= started OR step IN ('review', 'written'))) AS converted,
           COUNT(*) FILTER (WHERE deadline <= :now) AS eligible,
           COUNT(*) FILTER (WHERE deadline > :now) AS pending
    FROM observations WHERE started <= :now AND (:since::timestamp IS NULL OR started >= :since)
    GROUP BY GROUPING SETS ((step), (step, deck_id))
    HAVING GROUPING(deck_id) = 1 OR deck_id IS NOT NULL
  SQL
end
