# What a payment is for, and so what "done" means once the money is in. vpago's payment pages, processor,
# capture/cancel guards and status markers ask the payment's adapter (Spree::Payment#payment_adapter)
# instead of the order, because a payment can be taken on an order that is already complete (a reschedule
# balance, an upgrade), where a complete order says nothing about this payment.
#
# A host app adds a use case by subclassing this and storing the class name in the payment's
# `adapter_class` when it creates the payment. A blank `adapter_class` is Order: the checkout payment.
module Vpago
  module PaymentAdapters
    class Base
      attr_reader :payment, :order

      def initialize(payment, order: payment.order)
        @payment = payment
        @order = order
      end

      # Whether the work this payment pays for is done. Read fresh: the processing page, guards and jobs
      # each ask at a different moment.
      def completed?
        raise NotImplementedError
      end

      # Whether a gateway callback has nothing left to run for this payment, so a repeated pushback doesn't
      # queue the processor again. Not just #completed?: a pre-auth payment whose work is done still waits for
      # its capture, which the processor's re-run queues.
      def settled? = completed? && payment.completed?

      # Whether the work can still be delivered, checked before a status check marks the payment paid
      # (the PaymentRequestUpdaters); an ineligible payment is marked failed. True by default: #complete!
      # re-checks what it needs under its own locks.
      def eligible? = true

      # Whether the work allows capturing an authorized payment (Spree::VpagoPaymentSource#can_capture? adds the
      # payment's own state). Once the work is done by default: capturing a checkout payment doesn't complete its
      # order, so capturing earlier would charge for a booking that never happened. An adapter whose host app
      # starts the work when the payment completes can allow it earlier, since capturing then delivers it.
      def can_capture? = completed?

      # Runs the work once the payment is confirmed: by the gateway (PaymentProcessor), or by ops or a status
      # check (PaymentStatusMarker, whose manual mark skips the payment state machine, so it can't rely on
      # completion callbacks). Must be safe to re-run. Returns a Spree::ServiceModule result.
      def complete!
        raise NotImplementedError
      end

      # A payment marked failed by ops or a status check. Leaves the order alone by default: it was
      # complete before this payment and stays so.
      def payment_failed!; end

      # Work that keeps running after #completed?, which the processing page waits for (see
      # UserInformers::Firebase#notify_step).
      def pending_completion_steps = []

      # The status document the processing page listens on: statuses/cart/<created_at date>/<id> (the only
      # path the page may write to). The payment's by default, so a status left from an earlier payment on
      # the same order can't read as this one's success.
      def status_document_id = payment.number
      def status_document_created_at = payment.created_at

      def user_informer
        @user_informer ||= Vpago::UserInformers::Firebase.new(self)
      end
    end
  end
end
