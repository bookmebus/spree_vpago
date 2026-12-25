require 'spec_helper'

RSpec.describe Vpago::WingMiniApp::Checkout do
  let(:order) { create(:order, currency: 'USD') }
  let(:payment) { create(:wing_mini_app_payment, number: 'PJ0MYD2Y', amount: 19.9, order: order) }
  let(:instance) { described_class.new(payment) }

  describe '#payload' do
    it 'returns the account/amount/currency doPayment expects' do
      result = instance.payload

      expect(result[:account]).to eq('PJ0MYD2Y')
      expect(result[:amount]).to eq('19.90')
      expect(result[:currency]).to eq('USD')
      expect(result[:useDefault]).to be true
    end

    context 'when order currency is KHR' do
      let(:order) { create(:order, currency: 'KHR') }
      let(:payment) { create(:wing_mini_app_payment, number: 'PJ0MYD2Y', amount: 4000, order: order) }

      before { stub_wing_mini_app_credentials(app_id: 'WG_APPID_0001', secret_api_key: 'super-secret-key') }

      it 'sends KHR currency, 2-decimal amount pending Wing staging verification, and signs the KHR payload' do
        result = instance.payload
        signed = instance.signed_payload

        expect(result[:currency]).to eq('KHR')
        expect(result[:amount]).to eq('4000.00')
        expected_hash = Digest::SHA256.hexdigest('PJ0MYD2Y4000.00KHRSUPER-SECRET-KEY').upcase
        expect(signed[:additionalKey][:hash]).to eq(expected_hash)
      end
    end
  end
end
