module Vpago
  module PaymentSources
    # A link or renew attempt, carried by a signed, expiring token instead of a pending row:
    # Spree::PaymentSource requires a unique PayWay token, which ABA only issues after approval.
    # The token travels in the callback URL and back to the app, which returns it to `confirm`.
    class LinkToken
      PURPOSE = :payway_credentials_link
      EXPIRES_IN = 1.hour
      KEYS = %i[user_id payment_method_id kind request_id payment_source_id].freeze

      def self.generate(**attempt)
        verifier.generate(attempt.slice(*KEYS).compact.stringify_keys, purpose: PURPOSE, expires_in: EXPIRES_IN)
      end

      # Returns the attempt as a symbol-keyed hash, or nil when tampered with or expired.
      def self.decode(token)
        return if token.blank?

        verifier.verified(token, purpose: PURPOSE)&.symbolize_keys
      end

      # 5–24 letters and digits, as PayWay requires.
      def self.new_request_id
        "R#{SecureRandom.alphanumeric(19)}"
      end

      def self.verifier
        Rails.application.message_verifier(PURPOSE)
      end
    end
  end
end
