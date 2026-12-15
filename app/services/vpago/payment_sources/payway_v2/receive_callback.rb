module Vpago
  module PaymentSources
    module PaywayV2
      # ABA's callback after a link, a renewal, or a change the customer made in ABA Mobile. It is
      # unsigned, so its body is never saved: it only picks which attempt to check, and
      # Vpago::PaymentSources::ActivateJob asks ABA for the token.
      #
      # A link callback carries our link token in its URL. Renewals (the renew API takes no
      # callback_url) and ABA Mobile changes (remove, freeze, unfreeze) arrive at the profile's
      # pushback URL without one, so the pwt picks which of our items to recheck.
      class ReceiveCallback
        prepend Spree::ServiceModule::Base

        def call(link_token:, request_id:, pwt:)
          attempt = LinkToken.decode(link_token, allow_expired: true) || pushback_attempt(request_id, pwt)

          VpagoLogger.log(
            label: 'Vpago::PaymentSources::PaywayV2::ReceiveCallback',
            data: { request_id: attempt&.dig(:request_id), with_link_token: link_token.present?, enqueued: attempt.present? }
          )
          return failure(nil, :unknown_callback) if attempt.nil?

          Vpago::PaymentSources::ActivateJob.perform_later(attempt: attempt.stringify_keys)
          success(attempt: attempt)
        end

        private

        def pushback_attempt(request_id, pwt)
          return if request_id.blank? || pwt.blank?

          source = Spree::PaymentSources::PaywayV2.linked.find_by(gateway_payment_profile_id: pwt.to_s)
          return if source.nil?

          { user_id: source.user_id, payment_method_id: source.payment_method_id, kind: source.kind, request_id: request_id.to_s, payment_source_id: source.id }
        end
      end
    end
  end
end
