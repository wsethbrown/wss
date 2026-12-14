require "test_helper"

class Bottles::MergeTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @admin = users(:admin)
    @keep = Bottle.create!(name: "Bardstown Bourbon Company Collaborative Series Silver Oak")
    @dupe = Bottle.create!(name: "Bardstown Silver Oak", distillery: "Bardstown Bourbon Company",
                           region: "Kentucky", style: "Bourbon", abv: 54.0)
  end

  def merge! = Bottles::Merge.new(keep: @keep, merge: @dupe, admin: @admin).call

  def event_with(*bottles)
    event = events(:spring_blind)
    bottles.each_with_index do |bottle, i|
      EventBottle.create!(event: event, bottle: bottle, position: 50 + i)
    end
    event
  end

  test "moves reviews, pours, deck pours, edits and shelf entries, then deletes the merged bottle" do
    solo = Review.create!(user: users(:jane), bottle: @dupe, rating: 4.0)
    pour = EventBottle.create!(event: events(:spring_blind), bottle: @dupe, position: 9)
    deck = Presentation.create!(author: @admin, title: "Merge Deck", content: "x", price: 5)
    deck_pour = PresentationBottle.create!(presentation: deck, bottle: @dupe)
    edit = BottleEdit.create!(bottle: @dupe, user: users(:john), field: "region", proposed_value: "Bardstown")
    shelf = ShelfItem.create!(user: users(:john), bottle: @dupe, position: 1)

    result = merge!
    assert result.success?
    assert_equal({ reviews: 1, event_pours: 1, deck_pours: 1, edits: 1, shelf_items: 1 },
                 result.counts.slice(:reviews, :event_pours, :deck_pours, :edits, :shelf_items))
    assert_equal [ @keep.id ] * 5,
                 [ solo, pour, deck_pour, edit, shelf ].map { |row| row.reload.bottle_id }
    assert_not Bottle.exists?(@dupe.id)
  end

  test "the merged name becomes an alias, its aliases move, and its old address redirects" do
    BottleAlias.create!(bottle: @dupe, name: "BBC Silver Oak", source: "member")
    BottleSlugRedirect.create!(slug: "older-slug", bottle: @dupe)
    old_slug = @dupe.slug
    merge!

    assert_equal [ "BBC Silver Oak", "Bardstown Silver Oak" ], @keep.aliases.pluck(:name).sort
    assert_equal "merge", @keep.aliases.find_by(name: "Bardstown Silver Oak").source
    assert_equal [ @keep.id, @keep.id ], BottleSlugRedirect.where(slug: [ old_slug, "older-slug" ]).order(:id).pluck(:bottle_id)
    assert Bottle.match("bardstown silver oak").first.same?
  end

  test "blank facts on the kept bottle are filled from the merged one, and nothing is overwritten" do
    @keep.update!(style: "Straight Bourbon")
    merge!
    @keep.reload
    assert_equal [ "Bardstown Bourbon Company", "Kentucky", "Straight Bourbon", 54.0 ],
                 [ @keep.distillery, @keep.region, @keep.style, @keep.abv.to_f ]
    assert_equal Bottles::NameKey.key(@keep.name, @keep.distillery), @keep.name_key
  end

  test "an image carries over only when the kept bottle has none" do
    jpg = -> { { io: File.open(file_fixture("sample_review.jpg")), filename: "p.jpg", content_type: "image/jpeg" } }
    @dupe.pinned_label_image.attach(jpg.call)
    @dupe.label_image.attach(jpg.call)
    @keep.label_image.attach(jpg.call)
    kept_label = @keep.label_image.blob
    moved_pin = @dupe.pinned_label_image.blob

    perform_enqueued_jobs { merge! }
    @keep.reload
    assert_equal moved_pin, @keep.pinned_label_image.blob
    assert_equal kept_label, @keep.label_image.blob
    assert ActiveStorage::Blob.exists?(moved_pin.id), "the carried image must survive the merged bottle's deletion"
  end

  test "when both bottles are on one event the kept pour stays and that night's reviews are re-pointed" do
    event = event_with(@keep, @dupe)
    EventRsvp.new(event: event, user: users(:jane), status: "yes").save!(validate: false)
    review = Review.new(user: users(:jane), bottle: @dupe, event: event, rating: 3.5)
    review.save!(validate: false)

    result = merge!
    assert result.success?
    assert_equal 1, result.counts[:event_pours_dropped]
    assert_equal [ @keep.id ], event.event_bottles.where(bottle_id: [ @keep.id, @dupe.id ]).pluck(:bottle_id)
    assert_equal @keep.id, review.reload.bottle_id
    assert_equal event.id, review.event_id
  end

  test "conflicting solo reviews stop the entire merge in either direction" do
    jane = users(:jane)
    kept = Review.create!(user: jane, bottle: @keep, rating: 4.5, notes: "Oak")
    duplicate = Review.create!(user: jane, bottle: @dupe, rating: 2.0, notes: "Bitter")
    other = Review.create!(user: users(:john), bottle: @dupe, rating: 3.0)
    duplicate.images.attach(io: File.open(file_fixture("sample_review.jpg")), filename: "p.jpg", content_type: "image/jpeg")
    before = [ kept, duplicate, other ].map(&:attributes)
    [ [ @keep, @dupe ], [ @dupe, @keep ] ].each do |keep, dupe|
      service = Bottles::Merge.new(keep: keep, merge: dupe, admin: @admin)
      assert_equal 1, service.preview[:review_conflicts]
      assert_no_difference [ "Review.count", "Bottle.count", "BottleSlugRedirect.count", "BottleAlias.count" ] do
        result = service.call
        assert_not result.success?
        assert_match(/both reviews/i, result.error)
      end
      assert_equal before, [ kept, duplicate, other ].map { |review| review.reload.attributes }
      assert duplicate.images.attached?
    end
  end

  test "same event conflicts leave both pours and both reviews intact" do
    event = event_with(@keep, @dupe)
    [ @keep, @dupe ].each do |bottle|
      Review.new(user: users(:jane), bottle: bottle, event: event, rating: 4).save!(validate: false)
    end
    ids = [ @keep.id, @dupe.id ].sort
    assert_not merge!.success?
    assert_equal ids, event.event_bottles.where(bottle_id: ids).order(:bottle_id).pluck(:bottle_id)
    assert_equal ids, Review.where(event: event, bottle_id: ids).order(:bottle_id).pluck(:bottle_id)
  end

  test "a solo and event review by the same person can move together" do
    event = event_with(@dupe)
    solo = Review.create!(user: users(:jane), bottle: @keep, rating: 4)
    tasting = Review.new(user: users(:jane), bottle: @dupe, event: event, rating: 3)
    tasting.save!(validate: false)
    assert merge!.success?
    assert_equal [ solo.id, tasting.id ].sort, @keep.reviews.order(:id).ids
    assert_equal event, tasting.reload.event
  end

  test "colliding deck pours, shelf entries and pending edits keep the kept bottle's row" do
    deck = Presentation.create!(author: @admin, title: "Merge Deck", content: "x", price: 5)
    [ @keep, @dupe ].each do |bottle|
      PresentationBottle.create!(presentation: deck, bottle: bottle)
      ShelfItem.create!(user: users(:john), bottle: bottle, position: bottle.id)
      BottleEdit.create!(bottle: bottle, user: users(:john), field: "region", proposed_value: "Bardstown")
    end

    result = merge!
    assert result.success?
    assert_equal [ 0, 0, 0 ], result.counts.values_at(:deck_pours, :shelf_items, :edits)
    assert_equal [ 1, 1, 1 ], [ deck.presentation_bottles.count, users(:john).shelf_items.count, @keep.bottle_edits.count ]
  end

  test "preview counts what would move and changes nothing" do
    Review.create!(user: users(:jane), bottle: @dupe, rating: 4.0)
    assert_no_difference [ "Bottle.count", "BottleAlias.count", "BottleSlugRedirect.count" ] do
      preview = Bottles::Merge.new(keep: @keep, merge: @dupe, admin: @admin).preview
      assert_equal 1, preview[:reviews]
      assert_equal 0, preview[:review_conflicts]
    end
    assert_equal @dupe.id, Review.last.bottle_id
  end

  test "a bottle cannot be merged into itself" do
    result = Bottles::Merge.new(keep: @keep, merge: @keep, admin: @admin).call
    assert_not result.success?
    assert Bottle.exists?(@keep.id)
  end

  test "a failure part way through rolls everything back" do
    review = Review.create!(user: users(:jane), bottle: @dupe, rating: 4.0)
    Bottle.any_instance.stubs(:destroy!).raises(ActiveRecord::RecordNotDestroyed.new("no"))
    result = merge!
    assert_not result.success?
    assert_equal @dupe.id, review.reload.bottle_id
    assert_empty BottleAlias.where(bottle_id: @keep.id)
    assert Bottle.exists?(@dupe.id)
  end
end
