require 'spec_helper'

RSpec.describe Vpago::PaywayV2::PaymentRequestUpdater, type: :model do
  let(:gateway) { create(:payway_v2_gateway, auto_capture: true) }
  let(:payment_source) { create(:payway_payment_source, payment_method: gateway) }
  let(:user) { create(:user) }
  let(:order) { OrderWalkthrough.up_to(:payment) }
  let(:payment) { create(:payway_payment, payment_method: gateway, source: payment_source, order: order , state: 'processing') }

  describe 'ineligible items' do
    it 'marks the payment as failed due to insufficient stock' do
      allow(order.line_items).to receive(:all?).and_return(false)
      options = { updated_by_user_id: user.id }
      updater = Vpago::PaywayV2::PaymentRequestUpdater.new(payment, options)
      updater.call
      
      expect(payment.state).to eq('failed')
      expect(payment.source.payment_description).to eq('Items are not eligible due to insufficient stock')
    end
  end

  describe 'a payment on an already-complete order' do
    it "checks the gateway instead of failing the payment over the booked line items' stock" do
      payment.update_columns(adapter_class: 'Vpago::SpecSupport::WorkAdapter')
      allow(order.line_items).to receive(:all?).and_return(false)
      checker = double(:checker, success?: false, failed?: false)
      expect_any_instance_of(gateway.class).to receive(:check_transaction).and_return(checker)

      Vpago::PaywayV2::PaymentRequestUpdater.new(payment.reload, updated_by_user_id: user.id).call

      expect(payment.reload.state).to eq('processing')
    end
  end

  describe 'an already-paid order' do
    let(:checker) { double(:checker, success?: false, failed?: false) }

    before { allow(payment.order).to receive(:paid?).and_return(true) }

    it 'leaves a checkout payment alone' do
      expect_any_instance_of(gateway.class).not_to receive(:check_transaction)

      Vpago::PaywayV2::PaymentRequestUpdater.new(payment, updated_by_user_id: user.id).call
    end

    it "still checks a payment whose adapter's work isn't done" do
      payment.update_columns(adapter_class: 'Vpago::SpecSupport::WorkAdapter')
      expect_any_instance_of(gateway.class).to receive(:check_transaction).and_return(checker)

      Vpago::PaywayV2::PaymentRequestUpdater.new(payment, updated_by_user_id: user.id).call
    end
  end

  describe 'gateway timeout' do
    it 'leaves the payment untouched instead of marking it failed' do
      allow_any_instance_of(gateway.class).to receive(:check_transaction).and_raise(Faraday::TimeoutError)
      options = { updated_by_user_id: user.id }
      updater = Vpago::PaywayV2::PaymentRequestUpdater.new(payment, options)

      expect { updater.call }.not_to raise_error
      expect(payment.reload.state).to eq('processing')
    end
  end
end
