require 'spec_helper'

RSpec.describe Vpago::OrderDecorator, type: :model do
  describe '#available_payment_methods currency filtering' do
    let(:store) { create(:store, default_currency: 'USD', supported_currencies: 'USD,KHR') }
    let!(:payway_usd_only) do
      create(:payway_v2_gateway, name: 'PayWay USD', stores: [store], preferred_payment_option: 'abapay_khqr',
                                 supported_currencies: %w[USD])
    end
    let!(:payway_dual) do
      create(:payway_v2_gateway, name: 'PayWay KHR', stores: [store], preferred_payment_option: 'abapay_khqr',
                                 supported_currencies: %w[USD KHR])
    end
    let!(:acleda_usd_only) { create(:acleda_v2_gateway, name: 'ACLEDA USD', stores: [store]) }
    let!(:cash_on) { create(:cash_on_payment_method, name: 'Cash On', stores: [store]) }

    context 'when the order currency is KHR' do
      let(:order) { create(:order, store: store, currency: 'KHR') }

      it 'hides USD-only gateways and keeps KHR-enabled gateways plus unrestricted methods' do
        expect(order.available_payment_methods).to contain_exactly(payway_dual, cash_on)
      end
    end

    context 'when the order currency is USD' do
      let(:order) { create(:order, store: store, currency: 'USD') }

      it 'returns all USD-supporting payment methods' do
        expect(order.available_payment_methods).to contain_exactly(payway_usd_only, payway_dual, acleda_usd_only, cash_on)
      end
    end

    context 'when required_payway_payout? is true on a KHR order' do
      let(:vendor) { create(:vendor) }
      let(:usd_profile) do
        create(:payway_payout_profile, active: true, verified_at: Time.current, vendor: vendor,
                                       bank_account_number: '111111', preferred_currency: 'USD')
      end
      let(:khr_profile) do
        create(:payway_payout_profile, active: true, verified_at: Time.current, vendor: vendor,
                                       bank_account_number: '222222', preferred_currency: 'KHR')
      end
      let(:product) { create(:product_in_stock, vendor: vendor) }
      let(:order) { create(:order, store: store, currency: 'KHR') }
      let!(:line_item) { create(:line_item, order: order, product: product) }

      it 'excludes PayWay gateways when the required payout profile is USD-only' do
        Spree::PayoutProfileProduct.create!(product: product, payout_profile: usd_profile, required: true)

        expect(order.available_payment_methods).to eq([])
      end

      it 'includes KHR-enabled PayWay payout gateways when required and default payout profiles support KHR' do
        create(:payway_payout_profile, active: true, verified_at: Time.current, default: true,
                                       bank_account_number: '999999', preferred_currency: 'KHR')
        Spree::PayoutProfileProduct.create!(product: product, payout_profile: khr_profile, required: true)

        expect(order.available_payment_methods).to contain_exactly(payway_dual)
      end

      it 'excludes PayWay gateways when the default payout profile is USD-only' do
        create(:payway_payout_profile, active: true, verified_at: Time.current, default: true,
                                       bank_account_number: '999999', preferred_currency: 'USD')
        Spree::PayoutProfileProduct.create!(product: product, payout_profile: khr_profile, required: true)

        expect(order.available_payment_methods).to eq([])
      end
    end
  end
end
