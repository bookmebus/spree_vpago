module Vpago
  module PaywayV2
    module Credentials
      # Starts linking an ABA account: PayWay answers with an ABA Mobile deeplink (mobile) and a
      # QR string (web); the token itself arrives later through the callback / token details.
      class LinkAccount < Base
        # callback_url, return_deeplink_url: plain URLs; encoded here as PayWay expects.
        def initialize(payment_method, ctid:, request_id:, callback_url:, return_deeplink_url: nil)
          super(payment_method)
          @ctid = ctid
          @request_id = request_id
          @callback_url = callback_url
          @return_deeplink_url = return_deeplink_url
        end

        def path = 'api/payment-credential/v3/aof/link-account'

        def params
          {
            request_id: @request_id,
            request_time: request_time,
            merchant_id: merchant_id,
            ctid: @ctid,
            return_deeplink: return_deeplink,
            token_flag: token_flag,
            currency: currency,
            callback_url: callback_url
          }
        end

        def hash_fields
          [merchant_id, request_time, @ctid, return_deeplink, callback_url, @request_id, token_flag, currency]
        end

        def callback_url = strict_base64(@callback_url)

        def return_deeplink
          return if @return_deeplink_url.blank?

          strict_base64({ ios_scheme: @return_deeplink_url, android_scheme: @return_deeplink_url }.to_json)
        end

        def deeplink = response_value('deeplink')
        def qr_string = response_value('qr_string')
        def qr_image = response_value('qr_image')
      end
    end
  end
end
