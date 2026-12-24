require 'spec_helper'

RSpec.describe Vpago::PaymentAdapters::Base do
  let(:order) { create(:order, state: 'complete', completed_at: Time.current) }
  let(:payment) { create(:payway_v2_payment, order: order, adapter_class: 'Vpago::SpecSupport::WorkAdapter') }

  subject(:adapter) { payment.payment_adapter }

  describe '#settled?' do
    it 'waits for the work, whatever the order says' do
      order.update_columns(payment_state: 'paid')

      expect(adapter.settled?).to be false
    end

    # A pre-auth payment whose work is done still waits for its capture, which a repeated pushback queues.
    it 'waits for the payment to complete once the work is done' do
      adapter.complete!
      payment.update_columns(state: 'pending')

      expect(adapter.settled?).to be false

      payment.update_columns(state: 'completed')

      expect(adapter.settled?).to be true
    end
  end
end
