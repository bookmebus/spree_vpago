module Vpago
  module PaywayV2
    module Credentials
      # Link card answers with an HTML card form, so the customer's browser posts these params
      # (see vpago_payment_sources#link_card) instead of our server calling it; the token arrives
      # later through the callback / token details.
      class LinkCard < Base
        def initialize(payment_method, ctid:, request_id:, callback_url:, continue_success_url:)
          super(payment_method)
          @ctid = ctid
          @request_id = request_id
          @callback_url = callback_url
          @continue_success_url = continue_success_url
        end

        def path = 'api/payment-credential/v3/cof/link-card'
        def action_url = url

        def params
          {
            request_id: @request_id,
            request_time: request_time,
            merchant_id: merchant_id,
            ctid: @ctid,
            token_flag: token_flag,
            currency: currency,
            callback_url: callback_url,
            continue_success_url: continue_success_url
          }
        end

        alias gateway_params request_body

        # PayWay's sample also signs `frequency` and `amount`, which this request doesn't send;
        # blank fields add nothing to the signed string, so they are left out.
        def hash_fields
          [merchant_id, request_time, @ctid, callback_url, @request_id, token_flag, currency, continue_success_url]
        end

        def callback_url = strict_base64(@callback_url)
        def continue_success_url = strict_base64(@continue_success_url)

        # override: the browser posts this form, so there is no server request to make.
        def call
          raise NotImplementedError, 'Link card is posted by the browser; render #gateway_params instead.'
        end
      end
    end
  end
end
