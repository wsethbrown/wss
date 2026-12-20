# One row per consenting browser. Keep only the first time for each step.
# No URLs, form values, user agents, addresses, or invite codes.
class VisitorJourney < ApplicationRecord
  RETENTION = 180.days
  STEP_FIELDS = {
    library: :library_at, deck: :deck_at, slides: :slides_at,
    script: :script_at, pricing: :pricing_at, checkout: :checkout_at
  }.freeze

  belongs_to :user, optional: true
  belongs_to :presentation, optional: true
  has_secure_token :token

  def self.record_payment(user, invoice)
    amount = invoice.try(:amount_paid) || invoice.try(:[], "amount_paid")
    return unless amount.to_i.positive?

    where(user_id: user.id, paid_at: nil).where(created_at: RETENTION.ago..)
      .update_all(paid_at: Time.current, plan: user.subscription_plan)
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.warn "Conversion unavailable (#{e.class})"
  end

  def observe(step, account, deck = nil)
    return if paid_at || (user_id && user_id != account&.id)
    field = STEP_FIELDS[step]
    return if step && !field
    return if field && self[field] && (user_id || !account)

    if account && !user_id
      # Existing accounts do not turn into new signups on a second device.
      return if account.created_at < created_at || account.admin?
      update!(user: account, signup_at: Time.current)
    end

    return unless field
    attrs = { field => Time.current }
    attrs[:presentation_id] = deck.id if step == :deck && deck
    self.class.where(id: id, field => nil).update_all(attrs)
  end
end
