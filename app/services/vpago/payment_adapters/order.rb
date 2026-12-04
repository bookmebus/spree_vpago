# The checkout payment: paying completes the order.
module Vpago
  module PaymentAdapters
    class Order < Base
      # The order flow (Vpago::OrderProcessor, e.g. a free order) has no payment; nothing here reads one.
      def self.for_order(order) = new(nil, order: order)

      def completed? = order.completed?

      # A paid order has nothing left to process, as the callbacks checked before adapters existed.
      def settled? = order.paid?

      def eligible? = order.line_items.all?(&:sufficient_stock?)

      def complete! = Spree::Checkout::Complete.new.call(order: order)

      def payment_failed! = order.update(state: 'payment')

      def pending_completion_steps = order.pending_completion_steps

      # The order's document, shared by every payment on the order, as before adapters existed.
      def status_document_id = order.number
      def status_document_created_at = order.created_at
    end
  end
end
