# A payment taken on an order that is already complete, whose own work is a flag in the payment's metadata:
# stands in for a host app's adapter (a reschedule balance) in vpago's specs.
module Vpago
  module SpecSupport
    class WorkAdapter < Vpago::PaymentAdapters::Base
      def completed? = payment.reload.private_metadata.to_h['test_work_done'] == true

      def complete!
        payment.update_columns(private_metadata: payment.private_metadata.to_h.merge('test_work_done' => true))
        Spree::ServiceModule::Result.new(true, payment, nil)
      end
    end

    # A WorkAdapter whose host app finishes the work when the payment completes (a reschedule's ExecuteJob).
    class CaptureDeliversAdapter < WorkAdapter
      def can_capture? = true
    end
  end
end
