# The checkout payment: paying completes the order.
module Vpago
  module PaymentAdapters
    class Order < Base
      def completed? = order.completed?

      def eligible? = order.line_items.all?(&:sufficient_stock?)

      def complete! = Spree::Checkout::Complete.new.call(order: order)

      def payment_failed! = order.update(state: 'payment')

      def pending_completion_steps = order.pending_completion_steps

      # The order's document, shared by every payment on the order, as before adapters existed.
      def status_document = [order.created_at, order.number]
    end
  end
end
