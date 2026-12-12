# Replacement for Spree::Payments::Create. To look for existing payment instead of always create new one.
module Vpago
  module Payments
    class FindOrCreate
      prepend Spree::ServiceModule::Base

      def call(order:, params: {}) # rubocop:disable Lint/UnusedMethodArgument
        ApplicationRecord.transaction do
          run :find_payment_method
          run :find_saved_payment_source
          run :find_or_create_payment
        end
      end

      def find_payment_method(order:, params:)
        payment_method = order.available_payment_methods.find { |pm| pm.id.to_s == params[:payment_method_id]&.to_s }
        return failure(nil, :payment_method_not_found) if payment_method.blank?

        success(order: order, params: params, payment_method: payment_method)
      end

      # A saved ABA account or card (PayWay Credentials on File) to charge instead of showing the
      # checkout form. Must be the order user's, usable, and linked through this payment method.
      def find_saved_payment_source(order:, params:, payment_method:)
        # The app sends it inside source_attributes; accepted at the top level too.
        id = (params[:saved_payment_source_id] || params[:source_attributes].try(:[], :saved_payment_source_id)).presence
        return success(order: order, params: params, payment_method: payment_method, saved_payment_source: nil) if id.nil?

        saved_payment_source = payment_method.reusable_sources(order).find { |source| source.id.to_s == id.to_s }
        return failure(nil, :saved_payment_source_not_found) if saved_payment_source.nil?

        success(order: order, params: params, payment_method: payment_method, saved_payment_source: saved_payment_source)
      end

      def find_or_create_payment(order:, params:, payment_method:, saved_payment_source:)
        # Store credit is applied via the storefront's own POST .../checkout/add_store_credit,
        # never through create_payment. Its source_class (Spree::StoreCredit) has neither a
        # payment_method_id column nor the other fields a blank .new(...) below would need to
        # save, so falling through would raise ActiveModel::UnknownAttributeError instead of
        # producing a broken payment -- fail clearly instead.
        return failure(nil, :store_credit_must_be_applied_via_add_store_credit) if payment_method.is_a?(Spree::PaymentMethod::StoreCredit)

        payment = find_checkout_payment(order, payment_method, saved_payment_source) ||
                  order.payments.new(state: :checkout, amount: order.order_total_after_store_credit, payment_method: payment_method)

        if payment_method&.source_required? && payment.source.blank?
          source_attributes = {
            payment_option: params[:payment_option],
            payment_method_id: payment_method.id,
            user_id: order.user&.id,
            gateway_payment_profile_id: params[:gateway_payment_profile_id],
            gateway_customer_profile_id: params[:gateway_customer_profile_id],
            last_digits: params[:last_digits],
            month: params[:month],
            year: params[:year],
            name: params[:name],
            saved_payment_source_id: saved_payment_source&.id
          }.compact

          payment.source = payment_method.payment_source_class.new(source_attributes)
        end

        payment.save!

        return failure(payment) if payment.errors.any?

        success(order: order)
      end

      private

      # Reuses a checkout payment only when it charges the same saved item (or none), so switching
      # between saved items, or to the checkout form, makes a new payment instead of charging
      # the previous choice.
      def find_checkout_payment(order, payment_method, saved_payment_source)
        order.payments
             .where(state: :checkout, amount: order.order_total_after_store_credit, payment_method: payment_method)
             .detect { |payment| payment.source.try(:saved_payment_source_id) == saved_payment_source&.id }
      end
    end
  end
end
