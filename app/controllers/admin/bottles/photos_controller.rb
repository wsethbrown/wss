class Admin::Bottles::PhotosController < Admin::BaseController
  before_action :require_delete_rights!, if: -> { params[:decision] == "declined" }

  def update
    bottle = Bottle.find_by!(slug: params[:bottle_id])
    photo = bottle.bottle_photos.find(params[:id])
    decision = params[:decision]
    return head :bad_request unless decision.in?(%w[approved declined])

    if photo.decide!(decision, current_user)
      redirect_to admin_bottle_path(bottle), notice: "Photo #{decision}.", status: :see_other
    else
      redirect_to admin_bottle_path(bottle), alert: "Check the latest decision and pinned photo first.", status: :see_other
    end
  end
end
