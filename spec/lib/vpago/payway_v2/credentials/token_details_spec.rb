require 'spec_helper'

RSpec.describe Vpago::PaywayV2::Credentials::TokenDetails do
  let(:payment_method) { create(:payway_v2_gateway, preferred_host: 'https://checkout-sandbox.payway.com.kh') }
  let(:credential) do
    {
      ctid: 'BMPctid0001',
      token_flag: 'CITI_FLEX',
      source_of_fund: '*****1481',
      currency: 'USD',
      expired_at: '2027-03-10T15:47:38.8884292+07:00',
      pwt: '6451397B0BC9E807',
      type: 'ABA ACCOUNT',
      status: 1
    }
  end

  subject(:client) { described_class.new(payment_method, request_id: 'REQ0001') }

  before { allow(client).to receive(:request_time).and_return('20261210101010') }

  it 'posts to get-token-details signed by merchant_id, request_time, request_id' do
    posted = stub_credentials_post(client)

    client.call

    expect(posted[:url]).to eq 'https://checkout-sandbox.payway.com.kh/api/payment-credential/v3/token-management/get-token-details'
    expect(posted[:body]).to include('request_id' => 'REQ0001', 'merchant_id' => 'contigoasia', 'request_time' => '20261210101010')
    signed = [payment_method.preferred_merchant_id, '20261210101010', 'REQ0001'].join
    expect(posted[:body]['hash']).to eq payway_hash(payment_method.preferred_api_key, signed)
  end

  it 'reads an account token' do
    stub_credentials_post(client, response_body: { status: { code: '00' }, data: { payment_credential: credential } })

    client.call

    expect(client.token_issued?).to be true
    expect(client).to have_attributes(pwt: '6451397B0BC9E807', ctid: 'BMPctid0001', masked_number: '*****1481',
                                      kind: 'account', currency: 'USD', token_flag: 'CITI_FLEX')
    expect(client.expires_at).to eq Time.zone.parse('2027-03-10T15:47:38.8884292+07:00')
  end

  it 'reads a card token' do
    card = credential.merge(type: 'ABA CARD', source_of_fund: '**** **** **** 1242', expired_at: nil)
    stub_credentials_post(client, response_body: { status: { code: '00' }, payment_credential: card })

    client.call

    expect(client.kind).to eq 'card'
    expect(client.masked_number).to eq '**** **** **** 1242'
    expect(client.expires_at).to be_nil
  end

  it 'reads an active token as neither removed nor frozen' do
    stub_credentials_post(client, response_body: { status: { code: '00' }, data: { payment_credential: credential } })

    client.call

    expect(client).to have_attributes(token_removed?: false, token_frozen?: false)
  end

  it 'reads a token the customer removed in ABA Mobile' do
    stub_credentials_post(client, response_body: { status: { code: '00' }, data: { payment_credential: credential.merge(status: 0) } })

    client.call

    expect(client).to have_attributes(token_removed?: true, token_frozen?: false)
  end

  it 'reads a frozen token, status sent as a string' do
    stub_credentials_post(client, response_body: { status: { code: '00' }, data: { payment_credential: credential.merge(status: '2') } })

    client.call

    expect(client).to have_attributes(token_removed?: false, token_frozen?: true)
  end

  it 'reads a missing status as active' do
    stub_credentials_post(client, response_body: { status: { code: '00' }, data: { payment_credential: credential.except(:status) } })

    client.call

    expect(client).to have_attributes(token_removed?: false, token_frozen?: false)
  end

  it 'reports no token before ABA issues one' do
    stub_credentials_post(client, response_body: { status: { code: '00' }, data: {} })

    client.call

    expect(client.token_issued?).to be false
  end
end
