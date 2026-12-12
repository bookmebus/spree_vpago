module Vpago
  module PaywayV2
    module Credentials
      # Irreversible at ABA: a removed token declines every later payment.
      class Remove < Base
        def initialize(payment_method, ctid:, pwt:)
          super(payment_method)
          @ctid = ctid
          @pwt = pwt
        end

        def path = 'api/payment-credential/v3/token-management/remove-token'

        def params
          {
            request_time: request_time,
            merchant_id: merchant_id,
            ctid: @ctid,
            pwt: @pwt
          }
        end

        def hash_fields = [merchant_id, @ctid, request_time, @pwt]
      end
    end
  end
end
