module Vpago
  module PaymentSources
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
          payment_source_id: payment_source.id
        )

        client = Vpago::PaywayV2::Credentials::Renew.new(payment_source.payment_method, ctid: payment_source.ctid, pwt: payment_source.pwt, request_id: request_id).call
        log(payment_source, request_id, client)
        return failure(nil, client.error_message.presence || :renew_request_failed) unless client.success?

        success(
          kind: payment_source.kind,
          link_token: link_token,
          # Undocumented: assumed to answer like link-account. When it doesn't, ABA notifies the
          # customer in ABA Mobile itself and the app just polls `confirm`.
          deeplink: client.response_value('deeplink'),
          qr_string: client.response_value('qr_string'),
          qr_image: client.response_value('qr_image')
        )
      rescue Faraday::Error => e
        failure(nil, e.message)
      end

      private

      def log(payment_source, request_id, client)
        VpagoLogger.log(
          label: 'Vpago::PaymentSources::StartRenew',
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
