module Vpago
  # Saved accounts and cards, for every gateway that offers them (see
  # Spree::PaymentMethod#support_payment_sources?). What is shared lives here; each gateway's own
  # services live in its namespace, e.g. Vpago::PaymentSources::PaywayV2.
  module PaymentSources
    TOKEN_NOT_ISSUED = :token_not_issued
    CONNECTION_FAILED = :connection_failed

    # An activation with no answer yet rather than a refusal: `confirm` answers 202 so the app
    # keeps polling, and ActivateJob retries.
    def self.pending?(result)
      result.failure? && [TOKEN_NOT_ISSUED, CONNECTION_FAILED].include?(result.error.value)
    end
  end
end
