require 'spec_helper'

RSpec.describe Vpago::PaywayV2::Credentials::LinkAccount do
  let(:payment_method) do
    create(:payway_v2_gateway, preferred_host: 'https://checkout-sandbox.payway.com.kh', preferred_credentials_on_file_kind: 'account')
  end
  let(:callback_url) { 'https://api.example.com/vpago_payment_sources/callback?token=abc' }
  let(:return_deeplink_url) { 'bookmeplus://payment-methods' }

  subject(:client) do
    described_class.new(payment_method, ctid: 'BMPctid0001', request_id: 'REQ0001', callback_url: callback_url,
                                        return_deeplink_url: return_deeplink_url)
  end

  before { allow(client).to receive(:request_time).and_return('20261210101010') }

  it 'posts the documented JSON body to the link-account endpoint' do
    posted = stub_credentials_post(client)

    client.call

    expect(posted[:url]).to eq 'https://checkout-sandbox.payway.com.kh/api/payment-credential/v3/aof/link-account'
    expect(posted[:body]).to include(
      'request_id' => 'REQ0001',
      'request_time' => '20261210101010',
      'merchant_id' => 'contigoasia',
      'ctid' => 'BMPctid0001',
      'token_flag' => 'CITI_FLEX',
      'currency' => 'USD',
      'callback_url' => Base64.strict_encode64(callback_url)
    )
    expect(JSON.parse(Base64.strict_decode64(posted[:body]['return_deeplink'])))
      .to eq('ios_scheme' => return_deeplink_url, 'android_scheme' => return_deeplink_url)
  end

  it 'signs merchant_id, request_time, ctid, return_deeplink, callback_url, request_id, token_flag, currency' do
    signed = "contigoasia20261210101010BMPctid0001#{client.return_deeplink}#{client.callback_url}REQ0001CITI_FLEXUSD"

    expect(client.request_body[:hash]).to eq payway_hash(payment_method.preferred_api_key, signed)
  end

  it 'leaves return_deeplink out of the signature when absent' do
    client = described_class.new(payment_method, ctid: 'BMPctid0001', request_id: 'REQ0001', callback_url: callback_url)
    allow(client).to receive(:request_time).and_return('20261210101010')

    signed = "contigoasia20261210101010BMPctid0001#{client.callback_url}REQ0001CITI_FLEXUSD"

    expect(client.request_body[:return_deeplink]).to be_nil
    expect(client.request_body[:hash]).to eq payway_hash(payment_method.preferred_api_key, signed)
  end

  it 'reads the deeplink and QR from the response, top level or under data' do
    stub_credentials_post(client, response_body: { status: { code: '00' }, data: { deeplink: 'abamobilebank://x', qr_string: 'ABAAOF' } })

    client.call

    expect(client).to be_success
    expect(client.deeplink).to eq 'abamobilebank://x'
    expect(client.qr_string).to eq 'ABAAOF'
  end

  it 'keeps a non-JSON body for the logs instead of raising' do
    stub_credentials_post(client, response_body: '<html>502</html>', status: 502)

    client.call

    expect(client).not_to be_success
    expect(client.json_response).to include('raw_body' => '<html>502</html>', 'http_status' => 502)
  end
end
