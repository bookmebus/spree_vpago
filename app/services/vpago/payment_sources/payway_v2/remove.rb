module Vpago
  module PaymentSources
    module PaywayV2
      # Removes the token at ABA, then marks the item removed here.
      #
      # A network error leaves the item active and fails, so a caller (or job retry) can try again:
      # marking it removed first would hide a token that still charges at ABA. Any answer from ABA,
      # even an error, marks it removed: the usual error is a token the customer already removed in
      # ABA Mobile, and an item they asked to delete must not stay on screen either way.
      class Remove
        prepend Spree::ServiceModule::Base

        def call(payment_source:)
          return success(payment_source: payment_source) if payment_source.removed?

          client = Vpago::PaywayV2::Credentials::Remove.new(payment_source.payment_method, ctid: payment_source.ctid, pwt: payment_source.pwt).call
          payment_source.mark_removed!

          log(payment_source, client)
          success(payment_source: payment_source)
        rescue Faraday::Error => e
          VpagoLogger.error(label: 'Vpago::PaymentSources::PaywayV2::Remove failed', data: { payment_source_id: payment_source.id, error_class: e.class.name, error_message: e.message })
          failure(nil, :connection_failed)
        end

        private

        def log(payment_source, client)
          VpagoLogger.log(
            label: 'Vpago::PaymentSources::PaywayV2::Remove',
            data: {
              payment_source_id: payment_source.id,
              user_id: payment_source.user_id,
              masked_number: payment_source.masked_number,
              removed_at_aba: client.success?,
              response_status: client.json_response['status']
            }
          )
        end
      end
    end
  end
end
