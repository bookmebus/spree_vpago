module Vpago
  module PaywayV2
    module Credentials
      # Asks the customer (in ABA Mobile) to extend an account token by another 90 days.
      # Card tokens have no renewal API.
      class Renew < Base
        def initialize(payment_method, ctid:, pwt:, request_id:)
          super(payment_method)
          @ctid = ctid
          @pwt = pwt
          @request_id = request_id
        end

        def path = 'api/payment-credential/v3/token-management/renew-expired-account-token'

        def params
          {
            request_time: request_time,
            merchant_id: merchant_id,
            request_id: @request_id,
            ctid: @ctid,
            pwt: @pwt
          }
        end

        # Unlike the other endpoints, renewal signs ctid first.
        def hash_fields = [@ctid, request_time, @pwt, merchant_id, @request_id]

        # Undocumented: assumed to answer like link-account. When it doesn't, ABA notifies the
        # customer in ABA Mobile itself and the app just polls `confirm`.
        def deeplink = response_value('deeplink')
        def qr_string = response_value('qr_string')
      end
    end
  end
end
