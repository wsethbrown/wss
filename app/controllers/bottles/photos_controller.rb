class Bottles::PhotosController < ApplicationController
  include RateLimitedResponses
  before_action :authenticate_user!
  rate_limit to: 10, within: 1.hour, store: RateLimitStore, name: "catalog-photo",
             by: -> { "user-#{current_user.id}" }, with: -> { rate_limit_response("user") }

  def create
    bottle = Bottle.find_by!(slug: params[:bottle_id])
    submission = Bottles::PhotoUpload.build(bottle: bottle, user: current_user, file: params[:photo], consent: params[:consent])
    bottle.with_lock do
      if bottle.pinned_label_image.attached?
        return redirect_to bottle, alert: "This bottle already has an approved label photo.", status: :see_other
      end
      submission.save!
    end
    redirect_to bottle, notice: "Thanks. Your photo is waiting for staff review.", status: :see_other
  rescue Bottles::PhotoUpload::Invalid => e
    redirect_to bottle, alert: e.message, status: :see_other
  rescue ActiveRecord::RecordNotUnique
    redirect_to bottle, alert: "You already have a photo awaiting review.", status: :see_other
  end
end
