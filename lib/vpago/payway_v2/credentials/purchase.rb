module Vpago
  module PaywayV2
    module Credentials
      # Charges a linked ABA account or card server-to-server (no PIN, no checkout form).
      # Built on Vpago::PaywayV2::Base so amount + fee, names, return_params and payout are
      # exactly what the checkout form would send for the same payment.
      #
      # The response is not what decides the payment: callers confirm it with check-transaction,
      # which also makes a retry safe (tran_id is unique at ABA, so a second send is rejected).
      class Purchase < Vpago::PaywayV2::Base
        # Replaces Base#hash_hmac (which signs hash_data) with Requestable#hash_hmac(*fields), which
        # signs this request's hash_fields.
        include Requestable

        def initialize(payment, saved_payment_source, options = {})
          super(payment, options)
          @saved_payment_source = saved_payment_source
        end

        def path = 'api/payment-gateway/v3/purchase/payment-credential'

        # override: Base signs the payment's creation time, which the checkout form posts right
        # away; a saved-item charge can be retried by Sidekiq long after, so it signs "now".
        def req_time
          @req_time ||= Time.now.utc.strftime('%Y%m%d%H%M%S')
        end

        def ctid = @saved_payment_source.ctid
        def pwt = @saved_payment_source.pwt
        # The purchase API rejects the linking flag (Credentials::Base#token_flag).
        def token_flag = 'CITU_FLEX'
        def currency = @payment.currency

        # Base#type answers 'pre-auth'/'purchase' for the checkout form's `type`.
        def purchase_type = type

        # Same pushback endpoint as the checkout form: process_payment finds the payment
        # from return_params and only enqueues PaymentProcessorJob.
        def callback_url = return_url

        def params
          {
            request_time: req_time,
            merchant_id: merchant_id,
            tran_id: transaction_id,
            ctid: ctid,
            pwt: pwt,
            first_name: first_name,
            last_name: last_name,
            email: email,
            phone: phone,
            amount: amount,
            currency: currency,
            token_flag: token_flag,
            purchase_type: purchase_type,
            callback_url: callback_url,
            return_params: return_params,
            payout: payout
          }.compact
        end

        # items, custom_fields and shipping_fee are not sent, so they sign as empty strings.
        def hash_fields
          [
            req_time, merchant_id, transaction_id, amount, currency, nil, ctid, pwt,
            first_name, last_name, email, phone, purchase_type, callback_url, nil,
            return_params, payout, token_flag, nil
          ]
        end
      end
    end
  end
end
