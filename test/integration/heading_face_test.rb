require "test_helper"

# Headings are one upright face. A heading may still mark its turning phrase
# with <em>, but the phrase is never italic and never the reading serif: one
# rule in the Tailwind base layer decides how it looks, and nothing else
# restyles it (owner, December 2026).
class HeadingFaceTest < ActionDispatch::IntegrationTest
  TAILWIND = Rails.root.join("app/assets/tailwind/application.css")
  STUDIES = /index_next/ # design studies, not routed for visitors

  test "one base rule sets a heading's em upright in the heading's own face" do
    css = TAILWIND.read
    rule = css[/:is\(h1, h2, h3, h4, h5, h6\) em \{[^}]*\}/]
    assert rule, "expected the heading em rule in #{TAILWIND.basename}"
    assert_match(/font-style: normal/, rule)
    assert_match(/font-family: inherit/, rule)
    assert_no_match(/italic|Serif/i, rule)
  end

  test "no stylesheet gives a heading's em an italic or the reading serif" do
    Rails.root.glob("app/assets/{stylesheets,tailwind}/**/*.css").each do |file|
      file.read.scan(/([^{}]*\bh[1-6][^{}]*\bem\b[^{}]*)\{([^}]*)\}/).each do |selector, body|
        next unless selector.split(",").any? { |s| s =~ /\bh[1-6]\b.*\sem\s*\z/ }
        assert_no_match(/italic|Source Serif|font-reading/i, body, "#{file.basename}: #{selector.squish}")
      end
    end
  end

  test "no view restyles the em inside a heading" do
    offenders = Rails.root.glob("app/views/**/*.erb").reject { |f| f.to_s =~ STUDIES }
                     .select { |f| f.read =~ /\[&_em\]:(font-reading|italic)/ }
    assert_empty offenders.map { |f| f.relative_path_from(Rails.root).to_s }
  end

  test "page headings keep their words, with the phrase still marked" do
    get presentations_path
    assert_select "h1", text: "Pick a deck"
    assert_select "h1 em", text: "a deck"
    get root_path
    assert_select "h1 em", text: "a story."
  end
end
