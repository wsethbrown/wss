require "test_helper"

# The owner retired the dot-separated meta line ("A · B · C") in December
# 2026. Attribute lists are joined by DesignHelper#meta_line (commas); the dot
# stays only in the admin panel, the homepage study templates and the footer
# tagline. This keeps it from coming back.
class NoMiddleDotsTest < ActionDispatch::IntegrationTest
  DOT = /·|&middot;|&#183;|&#xb7;|\\u00b7/i
  SOURCES = %w[app/views app/helpers app/models app/controllers app/services app/mailers app/javascript].freeze
  ALLOWED_FILES = [
    %r{\Aapp/views/admin/}, %r{\Aapp/views/layouts/admin\.html\.erb\z}, %r{\Aapp/helpers/admin_[a-z_]+\.rb\z},
    %r{\Aapp/views/home/index_next\d*\.html\.erb\z}, %r{/concept_[^/]*\z}
  ].freeze
  FOOTER_TAGLINE = "Discover &middot; Share &middot; Savor".freeze

  test "no middle dot in public views, helpers or the code that feeds them" do
    offenders = SOURCES.flat_map do |dir|
      Dir.glob(Rails.root.join(dir, "**/*").to_s).select { |f| File.file?(f) }.flat_map do |file|
        path = Pathname(file).relative_path_from(Rails.root).to_s
        next [] if ALLOWED_FILES.any? { |allowed| path.match?(allowed) }
        File.read(file, encoding: "UTF-8").scrub.each_line.with_index(1).filter_map do |line, number|
          line = line.sub(FOOTER_TAGLINE, "") if path == "app/views/layouts/application.html.erb"
          "#{path}:#{number}: #{line.strip.truncate(90)}" if line.match?(DOT)
        end
      end
    end
    assert_empty offenders, "A middle dot is back. Join attributes with meta_line (DesignHelper), or write a sentence:\n#{offenders.join("\n")}"
  end

  test "the footer keeps its tagline, the one allowed dot" do
    get root_path
    assert_select "footer p", text: "Discover · Share · Savor"
  end

  test "the main public pages render without a middle dot outside the footer" do
    deck = Presentation.create!(author: users(:admin), title: "Dotless Deck", content: "A story.", price: 10,
                                category: "Scotch Whisky", difficulty: "Intermediate", duration: "45 min")
    deck.update_column(:published, true)
    society = societies(:single_malt)
    paths = [ root_path, presentations_path, presentation_path(deck), societies_path, society_path(society),
              reviews_path, bottle_path(bottles(:ardbeg_10)), review_path(reviews(:john_spring_ardbeg)), membership_path ]
    paths << society_event_path(society, society.events.first) if society.events.any?
    paths.each do |path|
      get path
      assert_response :success, path
      page = Nokogiri::HTML5(response.body)
      page.css("footer, script, style").each(&:remove)
      text = page.at_css("main").text
      refute_includes text, "·", "a middle dot on #{path}"
      # The commas that replaced the dots sit against the word before them.
      stray = text.scan(/\S+\s+,\s*\S*/).first
      assert_nil stray, "a comma with a space before it on #{path}: #{stray.inspect}"
    end
  end

  test "the three statements that were two halves around a dot" do
    get root_path
    assert_select ".plans-note", text: "Joining a society is free. Running one takes a membership."
    assert_select "p.note", text: "One credit a month with membership, or buy any deck outright."
    get membership_path
    assert_includes response.body, "Joining a society is free. Running one takes a membership."
    get societies_path
    assert_includes response.body, "Joining a society is free. Running one takes a membership."
  end

  test "a deck card's meta line reads as a list" do
    deck = Presentation.create!(author: users(:admin), title: "List Deck", content: "A story.", price: 10,
                                category: "Scotch Whisky", difficulty: "Intermediate", duration: "45 min")
    deck.update_column(:published, true)
    get presentations_path
    assert_includes response.body, "Scotch Whisky, intermediate, 45 min"
    get presentation_path(deck)
    assert_match(/Scotch Whisky, intermediate, 45 min/, response.body)
  end
end
