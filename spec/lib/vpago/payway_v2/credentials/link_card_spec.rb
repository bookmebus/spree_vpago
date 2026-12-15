require 'spec_helper'

RSpec.describe Vpago::PaywayV2::Credentials::LinkCard do
  let(:payment_method) do
    create(:payway_v2_gateway, preferred_host: 'https://checkout-sandbox.payway.com.kh', preferred_credentials_on_file_kind: 'card')
  end
  let(:callback_url) { 'https://api.example.com/vpago_payment_sources/callback?token=abc' }
  let(:continue_success_url) { 'https://api.example.com/vpago_payment_sources/link_card_done' }

  subject(:client) do
    described_class.new(payment_method, ctid: 'BMPctid0001', request_id: 'REQ0002', callback_url: callback_url,
                                        continue_success_url: continue_success_url)
  end

  before { allow(client).to receive(:request_time).and_return('20261210101010') }

  it 'builds the form the browser posts to link-card' do
    expect(client.action_url).to eq 'https://checkout-sandbox.payway.com.kh/api/payment-credential/v3/cof/link-card'
    expect(client.gateway_params).to include(
      request_id: 'REQ0002',
      merchant_id: 'contigoasia',
      ctid: 'BMPctid0001',
      token_flag: 'CITI_FLEX',
      currency: 'USD',
      callback_url: Base64.strict_encode64(callback_url),
      continue_success_url: Base64.strict_encode64(continue_success_url)
    )
  end

  it 'signs merchant_id, request_time, ctid, callback_url, request_id, token_flag, currency, continue_success_url' do
    signed = "contigoasia20261210101010BMPctid0001#{client.callback_url}REQ0002CITI_FLEXUSD#{client.continue_success_url}"

    expect(client.gateway_params[:hash]).to eq payway_hash(payment_method.preferred_api_key, signed)
  end

  it 'is never called server-side' do
    expect { client.call }.to raise_error(NotImplementedError)
  end
end
