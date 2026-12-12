require "test_helper"

# Three owner-supplied photographs (AI-generated, December 2026), each printed
# through shared/_duotone in the heavy two-ink variant, sized so the browser
# reserves their space, never behind text, and listed in
# docs/redesign/IMAGE_CREDITS.md.
class OwnerPhotosTest < ActionDispatch::IntegrationTest
  CREDITS = Rails.root.join("docs/redesign/IMAGE_CREDITS.md")

  def heavy_photo(scope, file)
    figures = css_select("#{scope} figure.duotone.duotone--heavy").select { |f| f.at_css("img")["src"].include?("photos/#{file}") }
    assert_equal 1, figures.size, "#{file} once inside #{scope}"
    figure = figures.first
    img = figure.at_css("img")
    assert img["alt"].present?, "a plain description of the photo"
    refute_includes img["alt"], "—"
    assert img["width"].to_i.positive? && img["height"].to_i.positive?, "sized, so the space is reserved"
    assert_equal "", figure.text.strip, "never behind text"
    [ figure, img ]
  end

  test "the homepage's founding panel prints the circle as the top of the house-rules card, as the invite prints its photograph" do
    get root_path
    assert_response :success
    _, img = heavy_photo(".panel", "founding-circle")
    assert_equal "lazy", img["loading"]
    assert_match(/friends/i, img["alt"])
    # The photograph is the top strip of the house-rules card (the invite
    # slide's arrangement), never a band of its own across the panel and
    # never holding text; the glasses, the year and the rules sit below it.
    assert_select ".panel > figure.duotone", 0
    assert_select ".panel .panel-charter > figure.duotone.panel-photo:first-child", 1
    assert_select ".panel .panel-story h2", text: /Born from a\s+real society\./
    assert_select ".panel .panel-charter .panel-glasses svg[data-glass]", 6
    assert_select ".panel .panel-charter .panel-year", text: "2019"
    assert_select ".panel .panel-charter ol.rules li", 4
    # Two photographs on the page (the invite and this one) plus the story
    # frame's presentational copy of the invite's.
    assert_select "figure.duotone", 3
    assert_select "figure.duotone img:not([alt=''])", 2
  end

  test "the contact page has the writing desk beside the addresses" do
    get contact_path
    assert_response :success
    figure, = heavy_photo("main", "contact-writing-desk")
    assert_select "figure.duotone", 1
    classes = figure["class"].split
    assert_includes classes, "aspect-[2/1]", "a short band above the list on phones"
    assert_includes classes, "lg:aspect-auto", "the list's height beside it on wide screens"
    assert_select "a[href^='mailto:']", 3
  end

  test "a society with no banner of its own shows the default table photograph" do
    society = societies(:single_malt)
    assert_not society.banner_image.attached?
    get society_path(society)
    assert_response :success
    figure, img = heavy_photo("main", "society-table-set")
    # The banner's own frame from small screens up; taller on phones (3:1 is a
    # sliver there) and shallower on wide screens, where a default should not
    # take the first screen.
    %w[aspect-[2/1] sm:aspect-[3/1] lg:aspect-[4/1]].each { |c| assert_includes figure["class"].split, c }
    assert_equal "eager", img["loading"], "it opens the page"
    assert_select "figure.duotone", 1
    assert_no_match(/og:image[^>]*society-table-set/, response.body, "never the link-preview image")
  end

  test "a society with its own banner shows that and not the default" do
    society = societies(:single_malt)
    society.banner_image.attach(io: File.open(Rails.root.join("app/assets/images/photos/society-table-set.jpg")), filename: "own-banner.jpg", content_type: "image/jpeg")
    get society_path(society)
    assert_response :success
    assert_select "figure.duotone", 0
    assert_no_match(/photos\/society-table-set/, response.body)
    assert_select "div.aspect-\\[3\\/1\\] img", 1
  end

  test "the three photographs are credited as owner-supplied" do
    credits = CREDITS.read
    %w[founding-circle.jpg contact-writing-desk.jpg society-table-set.jpg].each do |file|
      row = credits.lines.find { |l| l.include?(file) }
      assert row, "#{file} is listed"
      assert_match(/Owner-supplied, AI-generated \(December 2026\)/, row)
      assert File.size(Rails.root.join("app/assets/images/photos", file)) < 250_000
    end
  end
end
