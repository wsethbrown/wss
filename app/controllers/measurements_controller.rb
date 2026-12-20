class MeasurementsController < ApplicationController
  def create
    options = { expires: VisitorJourney::RETENTION.from_now, httponly: true, same_site: :lax, secure: request.ssl? }
    if params[:choice] == "yes" && !measurement_blocked?
      context = Rails.application.message_verifier(:measurement).verified(params[:context].to_s)
      return head :unprocessable_entity unless context

      attrs = context.symbolize_keys
      step = { "Library" => :library, "Deck" => :deck, "Membership" => :pricing }[attrs[:landing]]
      attrs[:presentation_id] = Presentation.published.find_by(id: attrs[:presentation_id])&.id if attrs[:presentation_id]
      visitor = visitor_journey || VisitorJourney.create!(attrs)
      visitor.observe(step, current_user)
      cookies.signed[:wss_visit] = options.merge(value: visitor.token)
      cookies[:wss_choice] = options.merge(value: "yes")
    else
      token = cookies.signed[:wss_visit]
      VisitorJourney.where(token: token).delete_all if token
      cookies.delete(:wss_visit)
      if params[:choice] == "reset"
        cookies.delete(:wss_choice)
      else
        cookies[:wss_choice] = options.merge(value: "no")
      end
    end

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: [
          turbo_stream.remove("measurement-prompt"),
          turbo_stream.update("measurement-preferences", partial: "shared/measurement_preferences")
        ]
      end
      format.html { redirect_back fallback_location: root_path, allow_other_host: false, status: :see_other }
    end
  end

  def preview
    step = { "slides" => :slides, "script" => :script }[params[:kind]]
    track_step(step) if step
    head :no_content
  end
end
