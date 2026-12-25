require 'spec_helper'

RSpec.describe Vpago::PaywayV2::Credentials::Purchase do
  let(:payment_method) { create(:payway_v2_gateway, preferred_host: 'https://checkout-sandbox.payway.com.kh') }
  let(:payment) { create(:payway_v2_payment, payment_method: payment_method, amount: 98.0) }
  let(:saved_payment_source) do
    create(:payway_v2_saved_payment_source, payment_method: payment_method, gateway_payment_profile_id: 'PWT1')
  end

  subject(:client) { described_class.new(payment, saved_payment_source) }

  before { allow(client).to receive(:req_time).and_return('20261210101010') }

  it 'posts the token purchase with the payment number as tran_id' do
    posted = stub_credentials_post(client)

    client.call

    expect(posted[:url]).to eq 'https://checkout-sandbox.payway.com.kh/api/payment-gateway/v3/purchase/payment-credential'
    expect(posted[:body]).to include(
      'tran_id' => payment.number,
      'ctid' => 'BMPctid0001',
      'pwt' => 'PWT1',
      'amount' => '98.00',
      'currency' => payment.currency,
      'token_flag' => 'CITU_FLEX',
      'purchase_type' => 'purchase',
      'callback_url' => client.return_url,
      'return_params' => client.return_params
    )
  end

  it 'signs the documented field order, with blank items, custom_fields and shipping_fee' do
    c = client
    signed = [
      '20261210101010', 'contigoasia', payment.number, '98.00', payment.currency, '', 'BMPctid0001', 'PWT1',
      c.first_name, c.last_name, c.email, c.phone, 'purchase', c.return_url, '',
      c.return_params, c.payout, 'CITU_FLEX', ''
    ].join

    expect(c.request_body[:hash]).to eq payway_hash(payment_method.preferred_api_key, signed)
  end

  it 'asks for a pre-auth when the payment method holds funds first' do
    payment_method.update!(enable_pre_auth: true, preferred_public_key: 'public-key')

    expect(client.params[:purchase_type]).to eq 'pre-auth'
  end

  it 'adds the transaction fee like the checkout form' do
    payment_method.update!(preferred_transaction_fee_fix: '1', preferred_transaction_fee_percentage: '0')

    expect(client.params[:amount]).to eq '99.00'
  end

  context 'when payment currency is KHR' do
    let(:order) { create(:order, currency: 'KHR') }
    let(:payment) { create(:payway_v2_payment, order: order, payment_method: payment_method, amount: 4000.0) }

    it 'formats KHR amount as a whole integer, sends KHR currency, and ignores USD transaction_fee_fix' do
      payment_method.update!(preferred_transaction_fee_fix: '1', preferred_transaction_fee_percentage: '0')

      expect(client.params[:amount]).to eq '4000'
      expect(client.params[:currency]).to eq 'KHR'

      signed = [
        '20261210101010', 'contigoasia', payment.number, '4000', 'KHR', '', 'BMPctid0001', 'PWT1',
        client.first_name, client.last_name, client.email, client.phone, 'purchase', client.return_url, '',
        client.return_params, client.payout, 'CITU_FLEX', ''
      ].join
      expect(client.request_body[:hash]).to eq payway_hash(payment_method.preferred_api_key, signed)
    end
  end
end
