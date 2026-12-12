module Vpago
  module PaymentSources
    # The saved items a user can pay this order with: active, not expired, linked through one of
    # the order's own payment methods (so tenant and vendor orders, which use other payment
    # methods, never offer them) and in the currency the item was linked for.
    class UsableForOrder
      def initialize(user:, order:)
        @user = user
        @order = order
      end

      def call
        payment_method_ids = @order.available_payment_methods
                                   .select { |pm| pm.respond_to?(:credentials_on_file?) && pm.credentials_on_file? && pm.credentials_currency == @order.currency }
                                   .map(&:id)
        return Spree::PaymentSources::PaywayV2.none if payment_method_ids.empty?

        Spree::PaymentSources::PaywayV2.usable.where(user_id: @user.id, payment_method_id: payment_method_ids)
      end
    end
  end
end
