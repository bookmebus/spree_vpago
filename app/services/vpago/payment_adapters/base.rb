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
      attr_reader :payment

      def initialize(payment)
        @payment = payment
      end

      def order = payment.order

      # Whether the work this payment pays for is done. Read fresh: the processing page, guards and jobs
      # each ask at a different moment.
      def completed?
        raise NotImplementedError
      end

      # Whether the work can still be delivered, checked before a status check marks the payment paid
      # (the PaymentRequestUpdaters); an ineligible payment is marked failed. True by default: #complete!
      # re-checks what it needs under its own locks.
      def eligible? = true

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

      # The status document the processing page listens on, as [created_at, document id] under
      # statuses/cart (the only path the page may write to). One per payment, so a status left from an
      # earlier payment on the same order can't read as this one's success.
      def status_document = [payment.created_at, payment.number]

      def user_informer
        @user_informer ||= Vpago::UserInformers::Firebase.new(order, adapter: self)
      end
    end
  end
end
