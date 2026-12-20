require "test_helper"

class Admin::TastingReportTest < ActiveSupport::TestCase
  setup do
    freeze_time
    @user = users(:one)
    @deck = Presentation.create!(title: "Bourbon Basics", price: 16.99, author: users(:admin), content: "A night in Kentucky")
    @deck.update_column(:published, true)
    @club = societies(:single_malt)
  end

  test "firsts are lifetime firsts and the seven day deadline includes the boundary" do
    @user.update_columns(created_at: 45.days.ago)
    welcome(@user, 40.days.ago)
    welcome(@user, 20.days.ago)
    Society.create!(name: "The first", creator: @user, is_private: true, created_at: 35.days.ago)
    Society.create!(name: "The second", creator: @user, is_private: true, created_at: 34.days.ago)
    buy(@user, 28.days.ago)
    2.times { plan(@user, 21.days.ago) }
    report = Admin::TastingReport.new
    %i[signup society redeem first_deck purchase].each do |step|
      assert_equal 1, report[step].converted, step
      assert_equal 1, report[step].eligible, step
      assert_equal 100, report[step].percent
    end
    assert_equal report[:purchase], report.decks.first[:result]
  end

  test "the first month includes unspent credits and excludes later events and immature signups" do
    [ @user, users(:john), users(:jane) ].each { |member| welcome(member, 50.days.ago) }
    welcome(users(:seth), 29.days.ago)
    buy(@user, 38.days.ago)
    buy(users(:john), 24.days.ago)
    plan(@user, 37.days.ago)
    plan(users(:john), 19.days.ago)
    report = Admin::TastingReport.new
    assert_equal Admin::TastingReport::Result.new(2, 3, 1), report[:chosen_30]
    assert_equal Admin::TastingReport::Result.new(1, 3, 1), report[:scheduled_30]
    assert_equal 2, report[:first_deck].converted
  end

  test "an early success is still pending and a missed deadline is a measured zero" do
    welcome(@user, 15.days.ago)
    buy(@user, 10.days.ago)
    plan(@user, 11.days.ago)
    plan(@user, 3.days.ago + 1.second)
    plan(users(:jane), 9.days.ago)
    plan(@user, 9.days.ago, deck: nil)
    welcome(users(:seth), 3.days.ago)
    buy(users(:seth), 2.days.ago)
    plan(users(:seth), 1.day.ago)
    report = Admin::TastingReport.new
    assert_equal Admin::TastingReport::Result.new(0, 1, 1), report[:first_deck]
    assert_equal 0, report[:first_deck].percent
    assert_nil report[:redeem].percent
  end

  test "a later purchase does not restart the first-deck clock and direct sales exclude free claims" do
    welcome(@user, 140.days.ago)
    buy(@user, 120.days.ago)
    other = Presentation.create!(title: "Rye", price: 16, author: users(:admin), content: "Rye")
    buy(@user, 15.days.ago, deck: other)
    buy(users(:jane), 20.days.ago, price: 12)
    buy(users(:john), 20.days.ago, price: 0)
    buy(users(:admin), 20.days.ago, price: 12)
    plan(users(:jane), 19.days.ago)
    report = Admin::TastingReport.new(period: "invalid")
    assert_equal "90", report.period
    assert_equal 0, report[:first_deck].eligible
    assert_equal Admin::TastingReport::Result.new(1, 2, 0), report[:purchase]
    assert_equal 1, Admin::TastingReport.new(period: "all")[:first_deck].eligible
  end

  test "only event recipients count, once each, with a reply after notification and before start" do
    event = plan(@user, 12.days.ago, start: 8.days.ago)
    future = plan(@user, 2.days.ago)
    [ users(:john), users(:jane), @user ].each do |member|
      2.times { Notification.create!(action: "event_created", user: member, notifiable: event, created_at: 11.days.ago) }
    end
    Notification.create!(action: "event_created", user: users(:john), notifiable: future)
    EventRsvp.insert_all!([ [ users(:john), 10.days.ago ], [ users(:jane), 12.days.ago ], [ users(:seth), 9.days.ago ] ].map do |member, at|
      { user_id: member.id, event_id: event.id, status: "no", created_at: at }
    end)
    assert_equal Admin::TastingReport::Result.new(1, 2, 1), Admin::TastingReport.new[:reply]
  end

  test "count each finished event once, only linked reviews, and only repeats in the same society" do
    first = plan(@user, 88.days.ago, start: 80.days.ago, finish: true)
    other = plan(@user, 87.days.ago, start: 75.days.ago, finish: true, club: societies(:bourbon_club))
    plan(@user, 30.days.ago, start: 20.days.ago, finish: true)
    plan(@user, 17.days.ago, start: 2.days.ago, finish: true)
    plan(@user, 18.days.ago, start: 14.days.ago)
    [ [ first, 80.days.ago + 10.minutes ], [ first, 79.days.ago ], [ other, 65.days.ago ], [ nil, 74.days.ago ] ].each_with_index do |(event, at), i|
      Review.insert!({ user_id: users(%i[one jane john one][i]).id, rating: 4, bottle_id: bottles(:lagavulin).id,
                       event_id: event&.id, notes: (i == 1 ? nil : "Orange zest"), created_at: at })
    end
    report = Admin::TastingReport.new
    assert_equal Admin::TastingReport::Result.new(1, 3, 1), report[:review]
    assert_equal 1, report[:written].converted
    Review.where(event: first).update_all(notes: " ")
    assert_equal 0, Admin::TastingReport.new[:written].converted
    assert_equal Admin::TastingReport::Result.new(1, 2, 0), report[:repeat]
  end

  test "repeat hosting follows the first qualifying society once per credit member" do
    welcome(@user, 85.days.ago)
    first, second = %w[Alpha Beta].map { |name| Society.create!(creator: @user, name: name, is_private: true) }
    plan(@user, 83.days.ago, start: 80.days.ago, finish: true, club: first)
    plan(@user, 81.days.ago, start: 79.days.ago, finish: true, club: second)
    plan(@user, 78.days.ago, start: 75.days.ago, finish: true, club: second)
    assert_equal Admin::TastingReport::Result.new(0, 1, 0), Admin::TastingReport.new[:member_repeat]
    plan(@user, 76.days.ago, start: 65.days.ago, finish: true, club: first)
    assert_equal Admin::TastingReport::Result.new(1, 1, 0), Admin::TastingReport.new[:member_repeat]
  end

  test "published recommendations show current coverage without requiring purchases" do
    @deck.presentation_bottles.create!(name: "Host's choice")
    @deck.presentation_bottles.create!(bottle: bottles(:eagle_rare))
    deck = Admin::TastingReport.new.decks.first
    assert_equal [ 1, 2 ], deck.values_at(:linked, :total)
    assert_nil deck[:result].percent
  end

  private

  def welcome(user, at)
    CreditTransaction.create!(user: user, amount: 1, transaction_type: "granted",
                              description: CreditTransaction::WELCOME_DESCRIPTION, created_at: at)
  end

  def buy(user, at, deck: @deck, price: nil)
    UserPresentation.create!(user: user, presentation: deck, purchase_type: price ? "direct" : "credit",
                             purchase_price: price, purchased_at: at)
  end

  def plan(user, at, deck: @deck, start: 1.month.from_now, finish: false, club: @club)
    Event.create!(title: "Our tasting", organizer: user, society: club, presentation: deck, created_at: at,
                  start_time: start, end_time: start + 1.hour, tasting_finished_at: (start + 1.hour if finish))
  end
end
