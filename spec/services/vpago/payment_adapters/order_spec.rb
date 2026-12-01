require 'spec_helper'

RSpec.describe Vpago::PaymentAdapters::Order do
  let(:order) { create(:order_with_line_items, state: :payment) }
  let(:payment) { create(:payway_v2_payment, order: order) }

  subject(:adapter) { described_class.new(payment) }

  it 'is the adapter of a payment without adapter_class' do
    expect(payment.payment_adapter).to be_a(described_class)
  end

  describe '#completed?' do
    it 'follows the order' do
      expect(adapter.completed?).to be false

      order.update_columns(state: 'complete', completed_at: Time.current)

      expect(adapter.completed?).to be true
    end
  end

  describe '#settled?' do
    it 'is whether the order is paid, as the callbacks checked before adapters' do
      payment.update_columns(amount: order.total, state: 'pending')
      expect(adapter.settled?).to be false

      payment.update_columns(state: 'completed')
      expect(adapter.settled?).to be true
    end
  end

  describe '#eligible?' do
    it "is whether the order's line items are still in stock" do
      expect(adapter.eligible?).to be true

      allow(order.line_items).to receive(:all?).and_return(false)

      expect(adapter.eligible?).to be false
    end
  end

  describe '#complete!' do
    it 'completes the order through checkout' do
      completer = instance_double(Spree::Checkout::Complete)
      allow(Spree::Checkout::Complete).to receive(:new).and_return(completer)
      expect(completer).to receive(:call).with(order: order).and_return(Spree::ServiceModule::Result.new(true, order, nil))

      expect(adapter.complete!).to be_success
    end
  end

  describe '#payment_failed!' do
    it 'sends the order back to the payment step' do
      order.update_columns(state: 'confirm')

      adapter.payment_failed!

      expect(order.reload.state).to eq('payment')
    end
  end

  it "listens on the order's status document" do
    expect(adapter.status_document_id).to eq(order.number)
    expect(adapter.status_document_created_at).to eq(order.created_at)
  end
end
