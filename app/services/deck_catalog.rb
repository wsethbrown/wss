# Both the public library and the first-night picker use the same published
# decks. Narrow the starting relation to what the host can use before filtering.
class DeckCatalog
  PICKS = {
    "first" => "First tasting",
    "short" => "Up to 3 pours",
    "blind" => "Blind tasting",
    "cocktails" => "Cocktails",
    "included" => "Included",
    "owned" => "In my library"
  }.freeze

  def initialize(scope, params, user)
    @scope, @params, @user = scope, params, user
  end

  def results
    matches = @scope.by_difficulty(@params[:difficulty]).by_tag(@params[:tag])
    if (category = @params[:category]).is_a?(String) && category.present?
      # The main category can be broader than the subject, e.g. Bourbon
      # Basics is filed under American Whiskey and tagged bourbon.
      topic = category.downcase.sub(/ (whisky|whiskey)\z/, "")
      tagged = PresentationTag.joins(:tag).where(tags: { name: [ category.downcase, topic ] })
      matches = matches.where(category: category).or(matches.where(id: tagged.select(:presentation_id)))
    end
    matches = search(matches, @params[:search].strip) if @params[:search].is_a?(String) && @params[:search].present?
    case @params[:pick]
    when "first" then matches.where(difficulty: "Beginner")
    when "short" then matches.where(id: PresentationBottle.group(:presentation_id).having("COUNT(*) <= 3").select(:presentation_id))
    when "blind" then matches.where(category: "Blind Tasting")
    when "cocktails" then matches.where(category: "Cocktails")
    when "included" then matches.where(included_with_membership: true)
    when "owned" then @user ? matches.where(id: @user.user_presentations.select(:presentation_id)) : matches.none
    else matches
    end
  end

  private

  # Subqueries avoid multiplying rows for decks with several matching pours.
  def search(matches, query)
    pattern = "%#{Presentation.sanitize_sql_like(query.tr("’", "'"))}%"
    pours = PresentationBottle.left_joins(:bottle).where(
      "replace(concat_ws(' ', presentation_bottles.name, bottles.name, bottles.distillery), '’', '''') ILIKE ?", pattern
    )
    tagged = PresentationTag.joins(:tag).where("tags.name ILIKE ?", pattern)
    matches.where("replace(concat_ws(' ', presentations.title, presentations.subtitle, presentations.category, presentations.description), '’', '''') ILIKE ?", pattern)
           .or(matches.where(id: pours.select(:presentation_id)))
           .or(matches.where(id: tagged.select(:presentation_id)))
  end
end
