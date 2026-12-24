require 'spec_helper'

RSpec.describe Vpago::PaymentStatusMarker do
  let(:order) { create(:order_with_line_items) }
  let(:payment) { create(:payway_v2_payment, order: order, state: 'checkout') }

  context 'with a checkout payment' do
    it 'completes the order with the same completer as PaymentProcessor when marked paid' do
      completer = instance_double(Spree::Checkout::Complete)
      allow(Spree::Checkout::Complete).to receive(:new).and_return(completer)
      expect(completer).to receive(:call).with(order: order).and_return(Spree::ServiceModule::Result.new(true, order, nil))

      described_class.new(payment, status: true).call

      expect(payment.reload).to be_completed
    end

    it 'records why the order could not complete' do
      completer = instance_double(Spree::Checkout::Complete)
      allow(Spree::Checkout::Complete).to receive(:new).and_return(completer)
      allow(completer).to receive(:call).and_return(Spree::ServiceModule::Result.new(false, order, Spree::ServiceModule::ResultError.new('out of stock')))

      marker = described_class.new(payment, status: true)
      marker.call

      expect(marker.error_message).to eq('out of stock')
    end

    it 'sends the order back to payment when marked failed' do
      payment.update_columns(state: 'processing')
      described_class.new(payment, status: false, description: 'declined').call

      expect(payment.reload).to be_failed
      expect(order.reload.state).to eq('payment')
    end
  end

  context 'with a payment on an already-complete order' do
    before do
      order.update_columns(state: 'complete', completed_at: 1.day.ago)
      payment.update_columns(adapter_class: 'Vpago::SpecSupport::WorkAdapter')
    end

    it "leaves the booking complete when marked failed, instead of sending it back to checkout" do
      payment.update_columns(state: 'processing')
      described_class.new(payment, status: false, description: 'declined').call

      expect(payment.reload).to be_failed
      expect(order.reload.state).to eq('complete')
    end

    it "runs the payment's own work when marked paid" do
      described_class.new(payment, status: true).call

      expect(payment.reload).to be_completed
      expect(payment.payment_adapter).to be_completed
    end

    it 'runs it on a manual mark too, which skips the state machine' do
      admin = create(:user)

      described_class.new(payment, status: true, updated_by_user_id: admin.id, updated_reason: 'paid at counter').call

      expect(payment.reload).to be_completed
      expect(payment.payment_adapter).to be_completed
    end
  end
end
