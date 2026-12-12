require 'spec_helper'

# Paying with a saved ABA account or card: #purchase/#authorize charge it, then confirm with
# check-transaction exactly as for a checkout-form payment.
RSpec.describe Spree::Gateway::PaywayV2, type: :model do
  let(:payment_method) { create(:payway_v2_gateway, preferred_credentials_on_file_kind: 'account') }
  let(:user) { create(:user) }
  let(:order) { create(:order, user: user) }
  let(:saved) { create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method) }
  let(:source) { create(:payway_payment_source, payment_option: 'abapay_khqr', saved_payment_source: saved) }
  let(:payment) { create(:payway_v2_payment, order: order, payment_method: payment_method, source: source) }
  let(:checker) { instance_double(Vpago::PaywayV2::TransactionStatusV2, json_response: { 'status' => { 'code' => '00' } }) }

  before { allow(payment_method).to receive(:check_transaction).and_return(checker) }

  def stub_checker(success: false, pending: false, status_code: '00')
    allow(checker).to receive_messages(success?: success, pending?: pending, status_code: status_code)
  end

  describe '#purchase' do
    it 'charges the saved item with the payment number, then succeeds on APPROVED' do
      stub_checker(success: true)
      posts = stub_credentials_client(Vpago::PaywayV2::Credentials::Purchase)

      response = payment_method.purchase(nil, nil, payment.gateway_options)

      expect(response).to be_success
      expect(posts.first[:body]).to include('tran_id' => payment.number, 'pwt' => saved.pwt, 'ctid' => saved.ctid, 'purchase_type' => 'purchase')
    end

    it 'keeps the account 90 days from an approved charge, as ABA does' do
      saved.update!(expires_at: 5.days.from_now)
      stub_checker(success: true)
      stub_credentials_client(Vpago::PaywayV2::Credentials::Purchase)

      payment_method.purchase(nil, nil, payment.gateway_options)

      expect(saved.reload.expires_at).to be_within(1.minute).of(90.days.from_now)
    end

    it 'leaves the expiry alone when the charge is declined' do
      saved.update!(expires_at: 5.days.from_now)
      stub_checker(status_code: '3')
      stub_credentials_client(Vpago::PaywayV2::Credentials::Purchase)

      expect { payment_method.purchase(nil, nil, payment.gateway_options) }.not_to(change { saved.reload.expires_at })
    end

    it 'retries while ABA reports the charge pending' do
      stub_checker(pending: true)
      stub_credentials_client(Vpago::PaywayV2::Credentials::Purchase)

      expect { payment_method.purchase(nil, nil, payment.gateway_options) }.to raise_error(ActiveMerchant::ConnectionError)
    end

    it 'retries when the charge response was lost and ABA has no transaction yet' do
      stub_checker(status_code: '6')
      stub_credentials_client(Vpago::PaywayV2::Credentials::Purchase, error: Faraday::TimeoutError.new('timeout'))

      expect { payment_method.purchase(nil, nil, payment.gateway_options) }.to raise_error(ActiveMerchant::ConnectionError)
    end

    it 'fails when ABA answered the charge and has no transaction for it' do
      stub_checker(status_code: '6')
      stub_credentials_client(Vpago::PaywayV2::Credentials::Purchase, response_body: { status: { code: '1', message: 'Token removed' } })

      expect(payment_method.purchase(nil, nil, payment.gateway_options)).not_to be_success
    end

    it 'fails without calling ABA when the saved item was removed meanwhile' do
      saved.mark_removed!
      expect(Vpago::PaywayV2::Credentials::Purchase).not_to receive(:new)
      expect(payment_method).not_to receive(:check_transaction)

      expect(payment_method.purchase(nil, nil, payment.gateway_options)).not_to be_success
    end

    it 'sends no charge for a checkout-form payment' do
      source.update!(saved_payment_source: nil)
      stub_checker(success: true)
      expect(Vpago::PaywayV2::Credentials::Purchase).not_to receive(:new)

      expect(payment_method.purchase(nil, nil, payment.gateway_options)).to be_success
    end
  end

  describe '#authorize' do
    it 'charges the saved item as a pre-auth' do
      payment_method.update!(enable_pre_auth: true, preferred_public_key: 'key')
      stub_checker(success: true)
      posts = stub_credentials_client(Vpago::PaywayV2::Credentials::Purchase)

      expect(payment_method.authorize(nil, nil, payment.gateway_options)).to be_success
      expect(posts.first[:body]['purchase_type']).to eq 'pre-auth'
    end

    it 'keeps the account 90 days from an approved pre-auth' do
      payment_method.update!(enable_pre_auth: true, preferred_public_key: 'key')
      saved.update!(expires_at: 5.days.from_now)
      stub_checker(success: true)
      stub_credentials_client(Vpago::PaywayV2::Credentials::Purchase)

      payment_method.authorize(nil, nil, payment.gateway_options)

      expect(saved.reload.expires_at).to be_within(1.minute).of(90.days.from_now)
    end
  end

  describe '#reusable_sources' do
    it "returns the order user's usable items for this method" do
      saved
      allow(order).to receive(:available_payment_methods).and_return([payment_method])
      other_method = create(:payway_v2_gateway, preferred_credentials_on_file_kind: 'card')
      create(:payway_v2_saved_payment_source, :card, user: user, payment_method: other_method)

      expect(payment_method.reusable_sources(order)).to contain_exactly(saved)
    end

    it 'returns nothing for a method that saves no items' do
      payment_method.update!(preferred_credentials_on_file_kind: nil)

      expect(payment_method.reusable_sources(order)).to eq []
    end
  end

  describe 'linking settings' do
    it 'leaves them blank on a new method, so the admin form shows nothing' do
      method = described_class.new

      expect(method.preferred_credentials_token_flag).to be_nil
      expect(method.preferred_credentials_payment_token_flag).to be_nil
      expect(method.preferred_credentials_currency).to be_nil
    end

    it 'falls back to the PayWay defaults when left blank' do
      expect(payment_method.credentials_token_flag).to eq 'CITI_FLEX'
      expect(payment_method.credentials_payment_token_flag).to eq 'CITU_FLEX'
      expect(payment_method.credentials_currency).to eq 'USD'
    end

    it 'uses the values set in admin' do
      payment_method.update!(preferred_credentials_token_flag: 'CITI_X', preferred_credentials_payment_token_flag: 'CITU_X',
                             preferred_credentials_currency: 'KHR')

      expect(payment_method.credentials_token_flag).to eq 'CITI_X'
      expect(payment_method.credentials_payment_token_flag).to eq 'CITU_X'
      expect(payment_method.credentials_currency).to eq 'KHR'
    end

    it 'rejects an unknown currency on a linking method' do
      payment_method.preferred_credentials_currency = 'EUR'

      expect(payment_method).not_to be_valid
    end
  end
end
