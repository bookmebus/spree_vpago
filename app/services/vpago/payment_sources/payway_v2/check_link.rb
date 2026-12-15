module Vpago
  module PaymentSources
    module PaywayV2
      # For the link page's poll: has the customer approved yet? Read only, as a payment's
      # check_transaction is; Activate saves the item, run by the app's `confirm` and ABA's callback.
      class CheckLink
        prepend Spree::ServiceModule::Base

        def call(payment_method:, attempt:)
          attempt = attempt.to_h.symbolize_keys
          details = Vpago::PaywayV2::Credentials::TokenDetails.new(payment_method, request_id: attempt[:request_id]).call
          return failure(nil, TOKEN_NOT_ISSUED) unless Activate.approved?(details, attempt)

          success(status: :linked)
        rescue Faraday::Error => e
          VpagoLogger.error(label: 'Vpago::PaymentSources::PaywayV2::CheckLink failed', data: { request_id: attempt[:request_id], error_class: e.class.name, error_message: e.message })
          failure(nil, CONNECTION_FAILED)
        end
      end
    end
  end
end
