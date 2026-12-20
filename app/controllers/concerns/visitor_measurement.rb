module VisitorMeasurement
  extend ActiveSupport::Concern
  PAGES = {
    "home#index" => "Home", "home#membership" => "Membership",
    "presentations#index" => "Library", "presentations#show" => "Deck",
    "reviews#index" => "Reviews", "reviews#show" => "Reviews",
    "bottles#show" => "Bottle", "societies#index" => "Societies",
    "societies#show" => "Society", "societies#join_by_invite" => "Invitation",
    "events#show" => "Event", "auth#unified" => "Sign in"
  }.freeze

  included do
    after_action :measure_visit
    helper_method :measurement_prompt, :measurement_blocked?
  end

  private

  def measurement_blocked?
    request.headers["Sec-GPC"] == "1" || request.headers["DNT"] == "1" ||
      request.user_agent.to_s.match?(/bot\b|crawler|spider|preview|headless/i)
  end

  def landing
    PAGES["#{controller_path}##{action_name}"]
  end

  def measurement_prompt
    return if measurement_blocked? || cookies[:wss_choice] || user_signed_in? || !landing
    return if request.headers["Turbo-Frame"].present? || request.headers["Sec-Purpose"].present?
    attributes = { landing: landing, source: acquisition_source,
                   device: request.user_agent.to_s.match?(/mobile|android|iphone/i) ? "Mobile" : "Desktop",
                   presentation_id: (@presentation&.id if landing == "Deck") }
    Rails.application.message_verifier(:measurement).generate(attributes, expires_in: 1.hour)
  end

  def acquisition_source
    return "Invitation" if landing == "Invitation" || session[:pending_invite_event].present?
    host = URI.parse(request.referer.to_s).host.to_s.downcase
    return "Direct or unknown" if host.blank? || host == request.host
    return "Search" if host.match?(/(\A|\.)(google|bing|duckduckgo)\./)
    return "Social" if host.match?(/(\A|\.)(reddit|instagram|facebook|t|x)\.(com|co)\z/)
    "Referral"
  rescue URI::InvalidURIError
    "Direct or unknown"
  end

  def visitor_journey
    return unless cookies[:wss_choice] == "yes" && !measurement_blocked?
    token = cookies.signed[:wss_visit]
    VisitorJourney.where(created_at: VisitorJourney::RETENTION.ago..).find_by(token: token) if token
  end

  def measure_visit
    return unless cookies[:wss_choice] == "yes" && request.get? && request.format.html? && response.successful?
    return if controller_path.start_with?("admin/") || request.headers["X-Sec-Purpose"].present? ||
      request.headers["Sec-Purpose"].present? || request.headers["Turbo-Frame"].present?
    step = { "Library" => :library, "Deck" => :deck, "Membership" => :pricing }[landing]
    track_step(step, @presentation) if step || user_signed_in?
  end

  def track_step(step, deck = nil)
    visitor_journey&.observe(step, current_user, deck)
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.warn "Visit measurement skipped (#{e.class})"
  end
end
