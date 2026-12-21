class ApplicationController < ActionController::Base
  # REMOVED `allow_browser versions: :modern` (2026-07-23). Its "modern"
  # threshold 406'd real users: Safari 17 on both Mac and iPhone got a "browser
  # not supported" page — a huge slice of a consumer audience locked out of the
  # whole site. It also broke link previews: iMessage's fetcher is Safari-based,
  # so it received the 406 (no OG tags) and rendered a bare-domain chip instead
  # of the invite card. This is a progressively-enhanced Hotwire app; a slightly
  # degraded experience on an old browser beats turning anyone away. If a
  # browser floor is ever wanted again, set an explicit low version, never
  # :modern, and confirm current Safari/iOS pass first.

  include Pundit::Authorization
  include ActivityLogger
  include VisitorMeasurement

  # before_action :authenticate_user!
  around_action :set_timezone

  rescue_from Pundit::NotAuthorizedError, with: :user_not_authorized
  # Invite-link peek: whoever signs up or in after viewing /invite/:token
  # joins that society on their first signed-in page load.
  before_action :consume_pending_invite

  # Add CSRF protection logging
  rescue_from ActionController::InvalidAuthenticityToken, with: :handle_csrf_error

  def health
    render json: { status: "ok", timestamp: Time.current }
  end

  private

  # If a signed-out visitor viewed an invite-link peek, the society's token
  # waits in the session; the first signed-in GET joins them and sends them
  # to their new society. Runs everywhere, exits in one comparison when idle.
  def consume_pending_invite
    return unless request.get? && user_signed_in? && session[:pending_invite_token].present?

    token = session.delete(:pending_invite_token)
    event_id = session.delete(:pending_invite_event)
    society = Society.find_by(invite_token: token)
    unless society
      # Token was regenerated or the society is gone; the invite dies here.
      Rails.logger.warn "Pending invite for user #{current_user.id} dropped: no society matches the stored token"
      return
    end

    if society.has_member?(current_user)
      redirect_to invite_destination(society, event_id) if event_id.present?
      return
    end

    society.society_memberships.create!(user: current_user, role: :member, status: :active)
    Rails.logger.info "Pending invite consumed: user #{current_user.id} joined society #{society.id} via invite link"
    log_activity(:society_joined, society)
    notify_society_admins_of_join(society, current_user)
    redirect_to invite_destination(society, event_id), notice: "Welcome to #{society.name}!"
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error "Pending invite failed for user #{current_user.id}, society #{society&.id}: #{e.message}"
  end

  def invite_destination(society, event_id)
    if event_id.to_s.match?(/\A[0-9]{1,18}\z/) && (event = society.events.find_by(id: event_id))
      return society_event_path(society, event) if policy(event).show?
    end
    society_path(society)
  end

  # Invite-link joins ring the admins' bells (owner rule: routine public
  # join/leave churn stays OFF the bell; it lands on the society Activity
  # page instead).
  def notify_society_admins_of_join(society, joiner)
    admins = [ society.creator ] + society.society_memberships.where(role: "admin", status: "active").includes(:user).map(&:user)
    admins.uniq.each do |admin|
      Notification.notify!(user: admin, actor: joiner, notifiable: society, action: "member_joined")
    end
  end

  # Scoped to the request: assigning Time.zone would leak this visitor's zone
  # into the next request served by the same thread.
  def set_timezone(&block)
    if browser_timezone.present?
      Time.use_zone(browser_timezone, &block)
    else
      yield
    end
  end

  def browser_timezone
    @browser_timezone ||= begin
      tz = cookies[:browser_timezone]
      return nil if tz.blank?
      ActiveSupport::TimeZone[tz] ? tz : nil
    end
  end
  helper_method :browser_timezone

  def user_not_authorized(exception = nil)
    log_authorization_denied(exception)
    flash[:alert] = "You are not authorized to perform this action."
    redirect_back(fallback_location: root_path)
  end

  # Every Pundit denial is logged (S16) so a "why can't I..." report can be traced:
  # who, which policy query, which record. Also used by SocietiesController.
  def log_authorization_denied(exception)
    return unless exception.is_a?(Pundit::NotAuthorizedError)

    record = exception.record
    target =
      if record.nil? then "no record"
      elsif record.is_a?(Class) then record.name
      elsif record.respond_to?(:id) then "#{record.class.name} #{record.id || 'new'}"
      else record.class.name
      end
    policy = exception.policy ? exception.policy.class.name : "no policy"
    actor = current_user ? "user #{current_user.id}" : "signed-out visitor"
    Rails.logger.warn "Authorization denied: #{actor} #{policy}##{exception.query} on #{target} " \
                      "(#{self.class.name}##{action_name})"
  end

  def handle_csrf_error
    # Log the fact of the failure without leaking tokens, session contents, or params.
    Rails.logger.warn "CSRF verification failed for #{self.class.name}##{action_name} (#{request.method} #{request.path})"
    redirect_to auth_path, alert: "Your session expired. Please try again."
  end

  # After any sign-in or sign-up: back to the page that sent the visitor to
  # sign in (Devise's stored location, set by authenticate_user! or by
  # remember_return_to), when it is a same-site path; otherwise the dashboard.
  # Reading the stored location consumes it.
  def after_sign_in_path_for(resource)
    stored = stored_location_for(resource)
    safe = ReturnPath.sanitize(stored)
    Rails.logger.warn "Stored return path for user #{resource.id} ignored: not a same-site path" if stored.present? && safe.nil?
    safe || dashboard_path
  end

  # Keep a requested return path for after sign-in (same browser). Refused
  # values are dropped and logged, never stored.
  def remember_return_to(value)
    return if value.blank?

    if (safe = ReturnPath.sanitize(value.to_s))
      store_location_for(:user, safe)
    else
      Rails.logger.warn "Return path refused for #{self.class.name}##{action_name}: not a same-site path"
    end
  end

  # The path waiting in this session for after sign-in, without consuming it.
  def pending_return_path
    ReturnPath.sanitize(session["user_return_to"])
  end
  helper_method :pending_return_path

  # "Sign in to ..." links carry the page they sit on.
  def sign_in_path_returning(path = request.fullpath)
    auth_path(return_to: ReturnPath.sanitize(path))
  end
  helper_method :sign_in_path_returning
end
