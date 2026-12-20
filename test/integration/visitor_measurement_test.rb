require "test_helper"

class VisitorMeasurementTest < ActionDispatch::IntegrationTest
  test "consent updates only the banner and preferences while the page stays open" do
    get presentations_path
    assert_select "#measurement-prompt form[data-turbo=false]", count: 0
    context = css_select("#measurement-prompt input[name=context]").first["value"]
    headers = { "Accept" => "text/vnd.turbo-stream.html" }

    assert_difference "VisitorJourney.count", 1 do
      post measurement_path, params: { context: context, choice: "yes" }, headers: headers
    end
    assert_response :ok
    assert_select "turbo-stream[action=remove][target=measurement-prompt]"
    assert_select "turbo-stream[action=update][target=measurement-preferences]"
    assert_includes response.body, preview_measurement_path
    assert_equal "yes", cookies[:wss_choice]
    post preview_measurement_path, params: { kind: "slides" }
    assert VisitorJourney.sole.slides_at

    post measurement_path, params: { choice: "no" }, headers: headers
    assert_response :ok
    assert_select "turbo-stream[action=remove][target=measurement-prompt]"
    assert_includes response.body, "Optional analytics are off."
    assert_not_includes response.body, preview_measurement_path
    assert_equal "no", cookies[:wss_choice]
    assert_empty VisitorJourney.all
  end

  test "visitors opt in before recording, signup and real payment are each counted once" do
    travel_to 45.days.ago do
      get presentations_path, headers: { "HTTP_REFERER" => "https://www.reddit.com/example?secret=1" }
      assert_equal 0, VisitorJourney.count
      context = css_select("input[name=context]").first["value"]
      post measurement_path, params: { context: context, choice: "yes" }
      assert_response :see_other
      visitor = VisitorJourney.sole
      assert_equal "Social", visitor.source
      assert_equal "Library", visitor.landing
      assert visitor.library_at
      get membership_path
      assert visitor.reload.pricing_at
      post preview_measurement_path, params: { kind: "script" }
      assert visitor.reload.script_at
      post preview_measurement_path, params: { kind: "paid" }
      visitor.observe(:paid, nil)
      assert_nil visitor.reload.paid_at
      post user_registration_path, params: { user: { first_name: "New", last_name: "Host", email: "host.test@example.com",
        password: "secret123", password_confirmation: "secret123" } }
      get dashboard_path
      user = User.find_by!(email: "host.test@example.com")
      assert_equal user.id, visitor.reload.user_id
      VisitorJourney.record_payment(user, { "amount_paid" => 0 })
      assert_nil visitor.reload.paid_at
      VisitorJourney.record_payment(user, { "amount_paid" => 999 })
      assert visitor.reload.paid_at
    end
    report = Admin::VisitorReport.new(Admin::TastingReport.new)
    assert_equal 1, report.rows["Overall"].sole["members"]
    assert_equal 1, report.rows["Overall"].sole["signups"]
    post measurement_path, params: { choice: "no" }
    assert_equal 0, VisitorJourney.count
  end

  test "privacy signals, tampering and opt-out prevent collection" do
    get root_path, headers: { "Sec-GPC" => "1" }
    assert_select "input[name=context]", count: 0
    post measurement_path, params: { choice: "yes", context: "fake" }
    assert_response :unprocessable_entity
    post measurement_path, params: { choice: "no" }
    get presentations_path
    assert_select "input[name=context]", count: 0
    assert_empty VisitorJourney.all
  end

  test "closed cohorts exclude late payments, early wins, expired records and previews after conversion" do
    [ [ 51, 15 ], [ 8, 6 ], [ 181, 179 ], [ 40, 34 ] ].each do |visit, payment|
      VisitorJourney.create!(source: "Search", device: "Mobile", landing: "Deck", deck_at: visit.days.ago,
        created_at: visit.days.ago, paid_at: payment.days.ago, script_at: 2.days.ago)
    end
    report = Admin::VisitorReport.new(Admin::TastingReport.new(period: "all"))
    assert_equal 1, report.pending
    assert_equal 2, report.rows["Overall"].sole["visitors"]
    assert_equal 1, report.rows["Overall"].sole["members"]
    assert_equal 0, report.rows["Overall"].sole["scripts"]
    sign_in users(:admin)
    get admin_root_path(period: "all")
    assert_response :success
    assert_select "#tastings", /1 of 2 became paying members/
  end
end
