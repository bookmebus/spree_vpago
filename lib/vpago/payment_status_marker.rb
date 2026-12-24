module Vpago
  class PaymentStatusMarker
    attr_accessor :payment, :error_message

    # :status, :description, :updated_by_user_id, updated_reason
    def initialize(payment, options = {})
      @payment = payment
      @options = options
      @options[:status] = @options[:status] || false
    end

    def call
      ActiveRecord::Base.transaction do
        update_payment_source
        update_payment_and_order
      end
    end

    private

    def update_payment_source
      source = @payment.source

      payment_status = @options[:status] ? 'success' : 'failed'
      source.payment_status = payment_status
      source.payment_description = @options[:description]
      ## for acleda, we already update the transaction_id at when checkout
      source.transaction_id = @options[:transaction_id] if @options[:transaction_id].present?
      source.preferred_wing_response = @options[:wing_response]
      source.preferred_acleda_response = @options[:acleda_response]
      source.preferred_payway_v2_response = @options[:payway_v2_response]

      if @options[:status]
        source.updated_by_user_id = @options[:updated_by_user_id]
        source.updated_reason = @options[:updated_reason]
        source.updated_by_user_at = Time.zone.now
      end

      return if source.save

      @error_message = source.errors.full_messages.join('\n')
    end

    def update_payment_and_order
      if @options[:status]
        transition_to_paid!
      else
        transition_to_failed!
      end

      order_updater
    end

    def transition_to_paid!
      complete_payment!
      complete_order!
      confirm_payouts!
    end

    def transition_to_failed!
      @payment.failure! unless @payment.failed?
      @payment.payment_adapter.payment_failed!

      notify_failed_payment
    end

    def order_updater
      @payment.order.update_with_updater!
    end

    def complete_payment!
      return if @payment.completed?

      # not follow state machine rule when it manual
      if @options[:updated_by_user_id].present?
        ApplicationRecord.transaction do
          @payment.state_changes.create!(previous_state: @payment.state, next_state: 'completed', name: 'payment')
          @payment.update(state: 'completed')
        end
      else
        @payment.complete!
      end
    end

    # Same completer as PaymentProcessor: the order goes through Spree's checkout, or, for a payment on an
    # already-complete order, its own work runs.
    def complete_order!
      result = @payment.payment_adapter.complete!
      @error_message ||= result.error.to_s if result.failure?
    end

    def payout_confirmed?
      @options[:payout_total] == @payment.payouts.sum(:amount)
    end

    def confirm_payouts!
      return unless payout_confirmed?

      @payment.payouts.find_each do |payout|
        payout.update!(state: :confirmed)
      end
    end

    def notify_failed_payment
      Rails.logger.info("Gateway error check with: #{@options[:description]} and will be marked as failed")
    end
  end
end
