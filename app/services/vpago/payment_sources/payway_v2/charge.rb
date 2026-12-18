module Vpago
  module PaymentSources
    module PaywayV2
      # Charges the saved ABA account or card a payment uses, then asks ABA whether it was paid.
      # Returns that check-transaction result as `checker`, which alone decides the payment, as it
      # does for a checkout-form payment. A charge that isn't settled yet raises
      # ActiveMerchant::ConnectionError instead, so PaymentProcessor retries it.
      #
      # Safe to run again: ABA rejects a repeated tran_id, so a retry can't charge twice.
      class Charge
        prepend Spree::ServiceModule::Base

        TRANSACTION_NOT_FOUND = '6'.freeze
        # Final, but the v2 checker doesn't count it as failed.
        REFUNDED = 'REFUNDED'.freeze

        def call(payment:)
          @payment = payment
          @saved_payment_source = payment.source.saved_payment_source

          response_lost = send_charge == :response_lost
          checker = @payment.payment_method.check_transaction(@payment)
          @payment.update(transaction_response: checker.json_response)

          if checker.success?
            @saved_payment_source.extend_expiry_after_payment!
          elsif unsettled?(checker, response_lost)
            # PaymentProcessor turns this into a Sidekiq retry instead of failing the payment.
            raise ActiveMerchant::ConnectionError.new("Payway Gateway: saved payment method charge for #{@payment.number} not settled yet", nil)
          end

          success(checker: checker)
        end

        private

        # When the charge is skipped ABA is still asked afterwards, because an earlier attempt may have
        # charged the item before its response was lost.
        def send_charge
          if (reason = skip_reason)
            log(sent: false, reason: reason)
            return :not_sent
          end

          client = Vpago::PaywayV2::Credentials::Purchase.new(@payment, @saved_payment_source).call
          log(sent: true, success: client.success?, response_status: client.json_response['status'])
          :answered
        rescue Faraday::Error => e
          VpagoLogger.error(label: 'Vpago::PaymentSources::PaywayV2::Charge failed', data: log_context.merge(error_class: e.class.name, error_message: e.message))
          :response_lost
        end

        # A retry can run long after the customer pressed pay. By then they may have paid, or be paying,
        # another way, and sending this charge too would take the money twice.
        def skip_reason
          return :item_unusable unless @saved_payment_source.usable?
          return :already_paid if @payment.payment_adapter.completed?

          :replaced_by_newer_payment if @payment.order.payments.exists?(['spree_payments.id > ?', @payment.id])
        end

        # Anything but a clear answer is retried: a server error, rate limit or unreadable reply to the
        # check says nothing about the charge, which may have gone through.
        #
        # "Not found" is only final when ABA answered the charge, meaning it refused it. After a lost
        # response the charge may never have arrived, so the retry sends it again.
        def unsettled?(checker, response_lost)
          return response_lost if status_code(checker) == TRANSACTION_NOT_FOUND

          !checker.failed? && checker.try(:payment_status) != REFUNDED
        end

        # The v1 checker, used for payments with payouts, has the same codes under `status`.
        def status_code(checker)
          checker.try(:status_code) || checker.try(:status)
        end

        def log(**result)
          VpagoLogger.log(label: 'Vpago::PaymentSources::PaywayV2::Charge', data: log_context.merge(result))
        end

        def log_context
          {
            payment_number: @payment.number,
            payment_source_id: @saved_payment_source.id,
            kind: @saved_payment_source.kind,
            masked_number: @saved_payment_source.masked_number
          }
        end
      end
    end
  end
end
