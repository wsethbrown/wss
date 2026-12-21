class Admin::PourMatchesController < Admin::BaseController
  def index
    @flexible = params[:filter] == "flexible"
    @pours = PresentationBottle.joins(:presentation).merge(Presentation.published)
      .where(bottle_id: nil, flexible: @flexible).includes(:presentation)
      .order("presentations.title", :position, :id).page(params[:page]).per(10)
  end

  def update
    pour = PresentationBottle.find(params[:id])
    pour.with_lock do
      unless pour.bottle_id.nil? && pour.name == params[:original] && pour.updated_at.iso8601(6) == params[:version]
        return redirect_to admin_pour_matches_path, alert: "This pour has changed. Check the current list."
      end

      case params[:decision]
      when "flexible", "review"
        pour.update!(flexible: params[:decision] == "flexible")
      when "create"
        # Recheck after confirmation in case another reviewer created it.
        name = params[:bottle_name].to_s.squish
        if name.blank? || Bottle.match(name).any?(&:same?)
          return redirect_to admin_pour_matches_path, alert: "Choose a distinct name or link the existing bottle."
        end
        pour.update!(bottle: Bottle.create!(name: name, created_by: current_user), flexible: false)
      when "link"
        pour.update!(bottle: Bottle.find(params[:bottle_id]), flexible: false)
      else
        return head :unprocessable_entity
      end
    end
    redirect_to admin_pour_matches_path, status: :see_other, notice: "Pour updated."
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    redirect_to admin_pour_matches_path, alert: "Check the bottle name and any duplicates on this deck."
  end
end
