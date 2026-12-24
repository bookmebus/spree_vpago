module Vpago
  module PaymentSources
    # A link or renew attempt, carried by a signed, expiring token instead of a pending row:
    # Spree::PaymentSource requires a unique PayWay token, which ABA only issues after approval.
    # The token travels in the callback URL and back to the app, which returns it to `confirm`.
    #
    # The expiry is kept in the payload rather than as the verifier's own, so ABA's callback can
    # still be read after it (see .decode).
    class LinkToken
      PURPOSE = :payway_credentials_link
      EXPIRES_IN = 1.hour
      # How long past EXPIRES_IN ABA's callback can still read the token (see .decode).
      CALLBACK_GRACE = 1.day
      # previous_expires_at: the item's expiry when a renewal started, so Activate can tell an
      # approved renewal from ABA reporting the token before approval.
      # platform: web|android|ios, so the link page shows a QR on web and opens the bank's app on a
      # phone, and only a phone gets a return deeplink.
      KEYS = %i[user_id payment_method_id kind request_id payment_source_id previous_expires_at platform].freeze

      def self.generate(**attempt)
        payload = attempt.slice(*KEYS).compact.stringify_keys.merge('exp' => EXPIRES_IN.from_now.to_i)
        verifier.generate(payload, purpose: PURPOSE)
      end

      # Returns the attempt as a symbol-keyed hash, or nil when tampered with or expired.
      #
      # allow_expired is for ABA's callback only: the customer can approve in ABA Mobile after the
      # hour, and dropping that callback would leave the item linked at ABA but missing here. It is
      # safe because Activate trusts only what Get token details reports, and checks the ctid. Still
      # bounded by CALLBACK_GRACE: the token travels in URLs and can end up in logs, and each
      # callback makes us call ABA.
      def self.decode(token, allow_expired: false)
        return if token.blank?

        payload = verifier.verified(token, purpose: PURPOSE)
        return if payload.nil?

        expires_at = Time.zone.at(payload['exp'].to_i)
        return if (allow_expired ? expires_at + CALLBACK_GRACE : expires_at).past?

        payload.except('exp').symbolize_keys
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
