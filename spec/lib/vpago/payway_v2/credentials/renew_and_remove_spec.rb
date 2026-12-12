require 'spec_helper'

RSpec.describe 'PayWay credentials renew and remove' do
  let(:payment_method) { create(:payway_v2_gateway, preferred_host: 'https://checkout-sandbox.payway.com.kh') }
  let(:api_key) { payment_method.preferred_api_key }

  describe Vpago::PaywayV2::Credentials::Renew do
    subject(:client) { described_class.new(payment_method, ctid: 'BMPctid0001', pwt: 'PWT1', request_id: 'REQ0003') }

    before { allow(client).to receive(:request_time).and_return('20261210101010') }

    it 'posts to renew, signed ctid first: ctid, request_time, pwt, merchant_id, request_id' do
      posted = stub_credentials_post(client)

      client.call

      expect(posted[:url]).to eq 'https://checkout-sandbox.payway.com.kh/api/payment-credential/v3/token-management/renew-expired-account-token'
      expect(posted[:body]).to include('ctid' => 'BMPctid0001', 'pwt' => 'PWT1', 'request_id' => 'REQ0003')
      signed = ['BMPctid0001', '20261210101010', 'PWT1', payment_method.preferred_merchant_id, 'REQ0003'].join
      expect(posted[:body]['hash']).to eq payway_hash(api_key, signed)
      expect(client).to be_success
    end
  end

  describe Vpago::PaywayV2::Credentials::Remove do
    subject(:client) { described_class.new(payment_method, ctid: 'BMPctid0001', pwt: 'PWT1') }

    before { allow(client).to receive(:request_time).and_return('20261210101010') }

    it 'posts to remove-token signed by merchant_id, ctid, request_time, pwt' do
      posted = stub_credentials_post(client)

      client.call

      expect(posted[:url]).to eq 'https://checkout-sandbox.payway.com.kh/api/payment-credential/v3/token-management/remove-token'
      expect(posted[:body]).to include('ctid' => 'BMPctid0001', 'pwt' => 'PWT1', 'merchant_id' => 'contigoasia')
      signed = [payment_method.preferred_merchant_id, 'BMPctid0001', '20261210101010', 'PWT1'].join
      expect(posted[:body]['hash']).to eq payway_hash(api_key, signed)
    end

    it 'is not successful when ABA answers an error' do
      stub_credentials_post(client, response_body: { status: { code: '04', message: 'Invalid token' } }, status: 400)

      client.call

      expect(client).not_to be_success
      expect(client.error_message).to eq 'Invalid token'
    end
  end
end
