module Vpago
  module PaymentSources
    module PaywayV2
      # Asks ABA to extend an account token; the customer approves it in ABA Mobile, then Activate
      # (with the payment_source_id in the link token) saves the new expiry.
      #
      # The renew API takes no callback_url, so ABA calls the profile's pushback URL without our
      # link token; the app's `confirm` with the returned link_token is the main way this finishes.
      class StartRenew
        prepend Spree::ServiceModule::Base

        def call(payment_source:)
          return failure(nil, :not_renewable) unless payment_source.renewable?

          request_id = LinkToken.new_request_id
          link_token = LinkToken.generate(
            user_id: payment_source.user_id,
            payment_method_id: payment_source.payment_method_id,
            kind: payment_source.kind,
            request_id: request_id,
            payment_source_id: payment_source.id,
            previous_expires_at: payment_source.expires_at&.to_i
          )

          client = Vpago::PaywayV2::Credentials::Renew.new(payment_source.payment_method, ctid: payment_source.ctid, pwt: payment_source.pwt, request_id: request_id).call
          log(payment_source, request_id, client)
          return failure(nil, client.error_message.presence || :renew_request_failed) unless client.success?

          success(kind: payment_source.kind, link_token: link_token, deeplink: client.deeplink, qr_string: client.qr_string)
        rescue Faraday::Error => e
          VpagoLogger.error(label: 'Vpago::PaymentSources::PaywayV2::StartRenew failed', data: { payment_source_id: payment_source.id, error_class: e.class.name, error_message: e.message })
          failure(nil, :connection_failed)
        end

        private

        def log(payment_source, request_id, client)
          VpagoLogger.log(
            label: 'Vpago::PaymentSources::PaywayV2::StartRenew',
            data: {
              payment_source_id: payment_source.id,
              user_id: payment_source.user_id,
              request_id: request_id,
              success: client.success?,
              response_status: client.json_response['status']
            }
          )
        end
      end
    end
  end
end
