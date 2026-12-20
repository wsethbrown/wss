# Small building blocks from the 2026 design system (docs/redesign/DESIGN_SYSTEM.md).
module DesignHelper
  # A link's words followed by its arrow, the arrow in its own span so it can
  # nudge on hover (application.css, .arrow). The text reads exactly as
  # "words →", so the link's accessible name does not change.
  # One line of attributes ("Bourbon, beginner, 45 min"): the present parts
  # joined by the site's one separator. The separator is decided here and
  # nowhere else (the owner retired the middle dot, December 2026; a test
  # keeps it out of public views). A plain String unless a part is HTML
  # (a link), so it can also feed JSON and data attributes.
  META_SEPARATOR = ", ".freeze

  def meta_line(*parts)
    parts = parts.flatten.compact_blank
    parts.any? { |part| part.respond_to?(:html_safe?) && part.html_safe? } ? safe_join(parts, META_SEPARATOR) : parts.join(META_SEPARATOR)
  end

  # A deck's category and level for a meta line: the category as stored (a
  # name: "Scotch Whisky"), the level in lower case after it ("beginner"),
  # or as stored when it opens the line.
  def deck_meta_parts(deck)
    category = deck.category.presence
    level = deck.difficulty.presence
    [ category, (category ? level&.downcase : level) ]
  end

  def suggested_pours(count)
    pluralize(count, "suggested pour") if count.positive?
  end

  # A deck's price for a meta line: "$9.99", or "free" ("Free" when it opens the line).
  def deck_price_part(deck, first: false)
    return number_to_currency(deck.price) unless deck.price.to_f.zero?
    first ? "Free" : "free"
  end

  # A name followed by its Century badge when it has one, with no stray space
  # when it has none (so a comma can follow the name directly).
  def with_century_badge(name, record, tone: :light)
    badge = render("shared/century_badge", record: record, tone: tone).to_s.strip.html_safe
    safe_join([ name, badge.presence ].compact, " ")
  end

  def with_arrow(text)
    safe_join([ text, " ", content_tag(:span, "→", class: "arrow") ])
  end

  # Use catalog art, then the first rendered slide, featured image or plain
  # green block. Always 16:9, 18px radius, hairline edge. Never the title on a box.
  #
  # Options:
  #   preloaded: an already-loaded attachment to show (skips the slide query)
  #   class:     extra classes for the wrapper
  #   alt:       alt text (defaults to the deck title)
  #   loading:   "lazy" (default) or "eager", for covers above the fold
  def deck_cover(deck, preloaded: nil, class: nil, alt: nil, loading: "lazy")
    extra = binding.local_variable_get(:class)
    wrapper = [ "deck-cover relative aspect-video w-full overflow-hidden rounded-[18px] border border-hairline bg-char", extra ].compact.join(" ")
    art = DeckCoverArt.for(deck)
    image = preloaded || deck_cover_attachment(deck) unless art

    content_tag(:div, class: wrapper) do
      if art || image
        style = if art
          art.image.end_with?(".svg") ? "object-fit: contain; background: #e6ce99" : "object-position: 50% #{art.position}%"
        end
        # Fades in if it is still loading when the page starts (the appear
        # controller's image target; cached covers are left alone).
        image_tag (art ? art.image : image_variant(image, :card)),
                  alt: alt || art&.alt || deck.title, loading: loading, style: style,
                  class: "absolute inset-0 h-full w-full object-cover motion-safe:transition-transform motion-safe:duration-300 motion-safe:group-hover:scale-[1.02]",
                  data: { appear_target: "image" }
      else
        content_tag(:div, class: "flex h-full w-full items-center justify-center") do
          render("shared/glass", level: 0, size: 52, tone: :cream, appear: false, css: "opacity-30")
        end
      end
    end
  end

  # The named variant of an attachment (:card, :hero, :avatar, :thumb), so pages never
  # serve the full-size upload. Falls back to the attachment itself only when it
  # cannot be transformed (a type libvips will not resize); that case is logged.
  def image_variant(attachment, name)
    return attachment unless attachment.respond_to?(:variable?)
    return attachment.variant(name) if attachment.variable?

    Rails.logger.warn "[image_variant] #{attachment.blob&.content_type.inspect} is not variable; serving the original (attachment #{attachment.try(:id)})"
    attachment
  end

  # The attachment deck_cover would show, or nil. One query at most; none when the
  # slide association was preloaded.
  def deck_cover_attachment(deck)
    if deck.slide_images.attached?
      attachments = deck.slide_images_attachments
      first = attachments.loaded? ? attachments.min_by(&:id) : attachments.order(:id).first
      return first if first
    end
    deck.featured_image if deck.featured_image.attached?
  end

  # A person's avatar: their profile image, else initials on a paper-green circle.
  # size is in pixels.
  def avatar(user, size: 40, class: nil)
    extra = binding.local_variable_get(:class)
    classes = [ "shrink-0 rounded-full", extra ].compact.join(" ")
    style = "width: #{size.to_i}px; height: #{size.to_i}px;"

    if user.profile_image.attached?
      image_tag image_variant(user.profile_image, :avatar), alt: user.display_name, class: "#{classes} object-cover", style: style
    else
      content_tag(:span, user.initials,
                  class: "#{classes} inline-flex items-center justify-center bg-whiskey-100 font-semibold text-ink",
                  style: "#{style} font-size: #{(size.to_i * 0.4).round}px;",
                  title: user.display_name, "aria-label": user.display_name)
    end
  end
end
