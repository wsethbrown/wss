require "test_helper"

class TastingGuideTest < ActionDispatch::IntegrationTest
  setup do
    @deck = Presentation.create!(title: "Mint Julep", author: users(:admin), price: 17.99,
      content: "Whole story for owners", tasting_guide: "mint-julep", preview_slide_count: 3,
      slide_script: (1..5).map { |n| { "title" => "Slide #{n}", "body" => "Sample number #{n}" } })
    5.times do |n|
      @deck.slide_images.attach(io: File.open(file_fixture("sample_review.jpg")), filename: "s#{n}.jpg", content_type: "image/jpeg")
    end
    @deck.update_column(:published, true)
  end

  test "guide exposes only the two unfaded samples and registration routes back to the deck" do
    get presentation_path(@deck)
    assert_response :success
    assert_select ".guide-frames button", 3
    assert_select ".guide-frames .teaser", 1
    assert_select "#deck-actions a[href=?]", auth_path(return_to: presentation_path(@deck)), text: /Buy for/
    assert_select "#deck-actions a[href=?]", membership_path(deck: @deck.id, anchor: "pricing")
    assert_match "Sample number 2", response.body
    assert_no_match(/Sample number [345]|Whole story for owners/, response.body)
    assert_select "#deck-downloads", 0
  end

  test "all catalog guides use the credited cover and sample the actual opening slides" do
    assert_equal 20, TastingGuide::EDITIONS.size
    TastingGuide::EDITIONS.each do |key, guide|
      @deck.update_columns(title: guide.name, tasting_guide: key)
      get presentation_path(@deck)
      assert_response :success
      assert_select ".guide-art img[alt=?]", guide.art.alt
      assert_select ".guide-frames button", 3
      assert_select "[data-guide-target=script]", 2
      assert_no_match(/Sample number [345]|Whole story for owners/, response.body)
    end
  end

  test "faded and mismatched scripts are never sent" do
    @deck.update_column(:preview_slide_count, 2)
    get presentation_path(@deck)
    assert_match "Sample number 1", response.body
    assert_no_match "Sample number 2", response.body
    @deck.update_column(:slide_script, @deck.slide_script.first(2))
    get presentation_path(@deck)
    assert_no_match "Sample number", response.body
  end

  test "a matching title alone cannot opt a standard deck into script previews" do
    @deck.update_column(:tasting_guide, nil)
    get presentation_path(@deck, design: "next")
    assert_select ".guide", 0
    assert_no_match "Sample number", response.body
    sign_in users(:admin)
    get presentation_path(@deck, design: "next", preview: "buyer")
    assert_select ".guide", 1
    assert_select "#deck-actions a[href='#buyer-preview']", 2
    assert_no_match(/Sample number 3|Whole story for owners/, response.body)
  end

  test "included members can present and read without spending a credit" do
    user = users(:jane)
    user.update!(subscription_status: "active", subscription_ends_at: 1.month.from_now)
    @deck.update_column(:included_with_membership, true)
    sign_in user
    get presentation_path(@deck)
    assert_select "#deck-actions", text: /Included with your membership/
    assert_select "a[href=?]", present_presentation_path(@deck)
    assert_no_match(/Whole story for owners|Read the story|Sample number 3/, response.body)
    assert_select "#deck-downloads"
    assert_select "#deck-actions a[href=?]", new_presentation_purchase_path(@deck), 0
  end

  test "owners and admins get slides and downloads without the transcript" do
    user = users(:jane)
    user.user_presentations.create!(presentation: @deck, purchase_type: "direct", purchase_price: 17.99, purchased_at: Time.current)
    [ user, users(:admin) ].each do |viewer|
      sign_in viewer
      get presentation_path(@deck)
      assert_select "#deck-story, a[href='#deck-story']", count: 0
      assert_no_match(/Whole story for owners|Sample number 3/, response.body)
      assert_select ".guide-frames button", 3
      assert_select "#deck-downloads"
      assert_select "a[href=?]", present_presentation_path(@deck)
      sign_out viewer
    end
  end

  test "a member with a credit still confirms the payment method at checkout" do
    user = users(:jane)
    user.update!(subscription_status: "active", subscription_ends_at: 1.month.from_now)
    CreditTransaction.record!(user: user, amount: 1, transaction_type: "granted")
    sign_in user
    get presentation_path(@deck)
    assert_select "#deck-actions a[href=?]", new_presentation_purchase_path(@deck), text: /Use a credit/
    assert_no_match(/Whole story for owners/, response.body)
    assert_equal 1, user.reload.credits
  end
end
