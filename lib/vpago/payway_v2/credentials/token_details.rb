module Vpago
  module PaywayV2
    module Credentials
      # The only trusted source of a token: the link/renew callback is unsigned, so activation
      # always reads the token from here by the attempt's request_id.
      class TokenDetails < Base
        def initialize(payment_method, request_id:)
          super(payment_method)
          @request_id = request_id
        end

        def path = 'api/payment-credential/v3/token-management/get-token-details'

        def params
          {
            request_time: request_time,
            request_id: @request_id,
            merchant_id: merchant_id
          }
        end

        def hash_fields = [merchant_id, request_time, @request_id]

        # Same shape as the callback's `payment_credential`; read from wherever PayWay puts it.
        def credential
          value = response_value('payment_credential') || json_response['data']
          value.is_a?(Hash) ? value : {}
        end

        def pwt = credential['pwt'].presence
        def ctid = credential['ctid'].presence
        def masked_number = credential['source_of_fund'].presence || credential['mask_pan'].presence
        def card_type = credential['card_type'].presence
        # Named apart from Base#token_flag and #currency, the request's values, so a signed field
        # never picks up the response's by mistake.
        def credential_token_flag = credential['token_flag'].presence
        def credential_currency = credential['currency'].presence

        def expires_at
          Time.zone.parse(credential['expired_at'].to_s) if credential['expired_at'].present?
        rescue ArgumentError
          nil
        end

        # A token is only usable once PayWay has issued one.
        def token_issued? = success? && pwt.present? && ctid.present?

        # PayWay's token status (1 is active); the customer can remove or freeze a token in ABA
        # Mobile. A missing status reads as active, so linking never stalls on it.
        STATUS_REMOVED = 0
        STATUS_FROZEN = 2

        def token_removed? = token_status == STATUS_REMOVED
        def token_frozen? = token_status == STATUS_FROZEN

        private

        def token_status
          Integer(credential['status'].to_s, exception: false)
        end
      end
    end
  end
end
