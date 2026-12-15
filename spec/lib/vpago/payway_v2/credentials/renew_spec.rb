require 'spec_helper'

RSpec.describe Vpago::PaywayV2::Credentials::Renew do
  subject(:client) { described_class.new(payment_method, ctid: 'BMPctid0001', pwt: 'PWT1', request_id: 'REQ0003') }

  let(:payment_method) { create(:payway_v2_gateway, preferred_host: 'https://checkout-sandbox.payway.com.kh') }

  before { allow(client).to receive(:request_time).and_return('20261210101010') }

  it 'posts to renew, signed ctid first: ctid, request_time, pwt, merchant_id, request_id' do
    posted = stub_credentials_post(client)

    client.call

    expect(posted[:url]).to eq 'https://checkout-sandbox.payway.com.kh/api/payment-credential/v3/token-management/renew-expired-account-token'
    expect(posted[:body]).to include('ctid' => 'BMPctid0001', 'pwt' => 'PWT1', 'request_id' => 'REQ0003')
    signed = ['BMPctid0001', '20261210101010', 'PWT1', payment_method.preferred_merchant_id, 'REQ0003'].join
    expect(posted[:body]['hash']).to eq payway_hash(payment_method.preferred_api_key, signed)
    expect(client).to be_success
  end
end
