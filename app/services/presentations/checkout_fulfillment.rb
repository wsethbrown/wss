module Presentations
  # Grants deck access for a paid Stripe Checkout session.
  #
  # ONE code path, called from two places, because relying on the webhook
  # alone left a real hole: the buyer is redirected back the instant Stripe
  # finishes, which can beat the webhook, and in local development the
  # webhook never arrives at all unless `stripe listen` is running. So the
  # return path fulfills synchronously and the webhook remains the backstop
  # for anyone who closes the tab.
  #
  # Idempotent by the existing (user, presentation) purchase check, so both
  # callers racing on the same session grant exactly one UserPresentation.
  class CheckoutFulfillment
    # Returns the UserPresentation (new or pre-existing), or nil when the
    # session isn't a paid deck purchase.
    #
    # raise_errors: the webhook passes true so an unexpected error (a database
    # blip mid-grant) propagates, the webhook answers 5xx, releases its claim
    # and Stripe retries. The return path leaves it false: the buyer's page
    # must not error, and the webhook remains the backstop.
    def self.fulfill!(session, expected_user: nil, raise_errors: false)
      metadata = session.respond_to?(:metadata) ? session.metadata : session["metadata"]
      user_id = metadata && (metadata["user_id"] || metadata[:user_id])
      presentation_id = metadata && (metadata["presentation_id"] || metadata[:presentation_id])
      session_id = session.try(:id) || session["id"]

      unless user_id && presentation_id
        Rails.logger.info "Checkout #{session_id}: not a deck purchase (no user/presentation metadata); nothing to fulfill"
        return nil
      end

      payment_status = session.try(:payment_status) || session["payment_status"]
      if payment_status.present? && payment_status != "paid"
        Rails.logger.warn "Checkout #{session_id}: payment_status #{payment_status}, refusing to grant deck #{presentation_id}"
        return nil
      end

      # A tampered session_id on the return URL must never grant someone
      # else's purchase to the person holding the link.
      if expected_user && expected_user.id.to_s != user_id.to_s
        Rails.logger.warn "Checkout #{session_id}: session belongs to user #{user_id}, not #{expected_user.id}; refusing"
        return nil
      end

      user = User.find_by(id: user_id)
      presentation = Presentation.find_by(id: presentation_id)
      unless user && presentation
        Rails.logger.error "Checkout #{session_id}: user #{user_id} or presentation #{presentation_id} missing; cannot fulfill"
        return nil
      end

      existing = UserPresentation.find_by(user: user, presentation: presentation)
      if existing&.direct_purchase?
        Rails.logger.info "Checkout #{session_id}: deck #{presentation.id} already granted to user #{user.id}; nothing to do"
        return existing
      end

      payment_intent_id = session.try(:payment_intent) || session["payment_intent"]
      amount_paid, intent_id = payment_details(payment_intent_id, presentation, session_id)
      paid = { purchase_type: "direct", purchase_price: amount_paid,
               stripe_payment_intent_id: intent_id, purchased_at: Time.current }

      # Serialize with credit spending. A card checkout opened in another
      # tab can still settle after the buyer has used a credit.
      purchase = user.with_lock do
        row = UserPresentation.lock.find_by(user: user, presentation: presentation)
        row ||= create_or_find_purchase(user, presentation, paid)
        if row&.credit_purchase? && payment_status == "paid"
          record_overlapping_payment!(row, paid, session_id, user, presentation)
        end
        row
      end
      Rails.logger.info "Checkout #{session_id}: deck #{presentation.id} for user #{user.id} (purchase #{purchase&.id})"
      purchase
    rescue => e
      Rails.logger.error "Checkout #{session_id} fulfillment failed for user #{user_id}, presentation #{presentation_id}: #{e.class}: #{e.message}#{' (re-raising for a Stripe retry)' if raise_errors}"
      raise if raise_errors
      nil
    end

    # A competing claim may win the unique index. Roll back the INSERT
    # to a savepoint before reading the winning purchase in this transaction.
    def self.create_or_find_purchase(user, presentation, paid)
      UserPresentation.transaction(requires_new: true) do
        UserPresentation.create!(paid.merge(user: user, presentation: presentation))
      end
    rescue ActiveRecord::RecordNotUnique
      UserPresentation.where(user: user, presentation: presentation).lock.first
    end
    private_class_method :create_or_find_purchase

    # Called under the user and purchase locks. Recording the payment and
    # restoring an actual, unrefunded spend must commit together. A repeat
    # webhook sees a direct purchase and cannot restore the credit twice.
    def self.record_overlapping_payment!(row, paid, session_id, user, presentation)
      row.update!(paid)
      spent = user.credit_transactions.for_presentation(presentation)
                  .where(transaction_type: %w[used refunded]).sum(:amount)
      if spent.negative?
        CreditTransaction.create!(user: user, presentation: presentation, amount: 1, transaction_type: "refunded",
                                  description: "Credit returned after card payment for #{presentation.title}")
      end
      Rails.logger.info "Checkout #{session_id}: recorded card payment for previously redeemed deck #{presentation.id}"
      row
    end
    private_class_method :record_overlapping_payment!

    # The charged amount, straight from Stripe when we can read it; the deck's
    # list price is the fallback so a Stripe hiccup never blocks access.
    def self.payment_details(payment_intent_id, presentation, session_id)
      return [ presentation.price, nil ] if payment_intent_id.blank?

      intent = Stripe::PaymentIntent.retrieve(payment_intent_id)
      amount = (intent.try(:amount) || intent["amount"]).to_i / 100.0
      [ amount, intent.try(:id) || intent["id"] ]
    rescue Stripe::StripeError => e
      Rails.logger.warn "Checkout #{session_id}: could not read payment intent #{payment_intent_id} (#{e.message}); recording list price"
      [ presentation.price, payment_intent_id ]
    end
    private_class_method :payment_details
  end
end
