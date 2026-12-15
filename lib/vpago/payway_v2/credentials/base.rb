module Vpago
  module PaywayV2
    module Credentials
      # Token-management endpoints run outside any order or payment (linking happens from the
      # account screen), so they read the merchant settings from the payment method directly.
      class Base
        include Requestable

        attr_reader :payment_method

        def initialize(payment_method)
          @payment_method = payment_method
        end

        def host = payment_method.preferred_host
        def api_key = payment_method.preferred_api_key
        def merchant_id = payment_method.preferred_merchant_id
        # PayWay's flag for linking an item; Purchase sends another one for paying with it.
        def token_flag = 'CITI_FLEX'
        def currency = payment_method.credentials_currency

        # Fixed per instance so the signed value and the sent value can never differ.
        def request_time
          @request_time ||= Time.now.utc.strftime('%Y%m%d%H%M%S')
        end
      end
    end
  end
end
