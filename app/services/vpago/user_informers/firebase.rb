require 'google/cloud/firestore'

module Vpago
  module UserInformers
    # order.tenant is available here but intentionally unused in #firebase_credentials —
    # processing.html.erb reads this same document path via the still-global
    # firebase_web_config Web SDK config, so this can't move to order.tenant's project
    # until that view also goes per-tenant.
    class Firebase
      # `adapter` (a PaymentAdapters::Base) decides which document is written and what counts as completed.
      # The order flow, which has no payment, passes PaymentAdapters::Order.for_order.
      def initialize(adapter)
        @adapter = adapter
      end

      def order = @adapter.order

      def payment_is_processing(processing:) = notify(:payment_is_processing, processing)
      def payment_is_retrying(processing:) = notify(:payment_is_retrying, processing)
      def order_is_processing(processing:) = notify(:order_is_processing, processing)
      def order_is_completed(processing:) = notify(:order_is_completed, processing)
      def payment_is_capturing(processing:) = notify(:payment_is_capturing, processing)
      def payment_capture_retrying(processing:) = notify(:payment_capture_retrying, processing)
      def payment_capture_unconfirmed(processing:) = notify(:payment_capture_unconfirmed, processing)
      def order_process_failed(processing:, reason_code:, reason_message: nil) = notify(:order_process_failed, processing, reason_code, reason_message)
      def payment_process_failed(processing:, reason_code:, reason_message: nil) = notify(:payment_process_failed, processing, reason_code, reason_message)

      # Reports a completion step's result (Order#pending_completion_steps) in its own document under
      # steps/, written only by the job that runs the step. Kept off the order's document so parallel
      # jobs never write to the same document, and adding a step never touches the others.
      def notify_step(key, status:)
        firestore_reference.col('steps').doc(key.to_s).set({ status: status, updated_at: Time.current })
      end

      def notify(message_code, processing, reason_code = nil, reason_message = nil)
        order.reload
        completed = completed?

        data = {
          processing: processing,
          message_code: message_code,
          reason_code: reason_code,
          reason_message: reason_message,
          order_state: order.state,
          payment_state: order.payment_state,
          # What the page treats as success (with the capture codes). Not order_state: a payment on an
          # already-complete order is done only when its own work is.
          completed: completed,
          # The steps the page waits for after completion. Re-read on every write, so it can only lag
          # behind a step that already finished — whose own document under steps/ says so.
          expected_steps: (pending_completion_steps if completed),
          updated_at: Time.current
        }.compact

        firestore_reference.set(data, merge: true)
        firestore_reference.col('histories').doc(message_code).set(data)
      end

      def firestore_reference
        @firestore_reference ||= firestore.col('statuses')
                                          .doc('cart')
                                          .col(@adapter.status_document_created_at.strftime('%Y-%m-%d'))
                                          .doc(@adapter.status_document_id)
      end

      def document_reference_path
        firestore_reference.path.split('/documents').last
      end

      def firestore
        @firestore ||= firebase_credentials.firestore
      end

      def firebase_credentials
        @firebase_credentials ||= SpreeCmCommissioner::FirebaseCredentialsResolver.resolve(tenant: nil)
      end

      private

      def completed? = @adapter.completed?

      def pending_completion_steps = @adapter.pending_completion_steps
    end
  end
end
