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
  let(:checker) { instance_double(Vpago::PaywayV2::TransactionStatusV2, call: nil, success?: true, json_response: { 'status' => { 'code' => '00' } }) }

  before { allow(Vpago::PaywayV2::TransactionStatusV2).to receive(:new).and_return(checker) }

  describe '#purchase' do
    it 'charges the saved item, then succeeds when ABA reports it paid' do
      posts = stub_credentials_client(Vpago::PaywayV2::Credentials::Purchase)

      expect(payment_method.purchase(nil, nil, payment.gateway_options)).to be_success
      expect(posts.first[:body]).to include('tran_id' => payment.number, 'purchase_type' => 'purchase')
    end

    it 'fails when ABA does not report it paid' do
      allow(checker).to receive_messages(success?: false, pending?: false, status_code: '6')
      stub_credentials_client(Vpago::PaywayV2::Credentials::Purchase)

      expect(payment_method.purchase(nil, nil, payment.gateway_options)).not_to be_success
    end

    it 'only checks a checkout-form payment, and keeps the response' do
      source.update!(saved_payment_source: nil)
      expect(Vpago::PaywayV2::Credentials::Purchase).not_to receive(:new)

      expect(payment_method.purchase(nil, nil, payment.gateway_options)).to be_success
      expect(payment.reload.transaction_response).to eq checker.json_response
    end
  end

  describe '#authorize' do
    it 'charges the saved item as a pre-auth' do
      payment_method.update!(enable_pre_auth: true, preferred_public_key: 'key')
      posts = stub_credentials_client(Vpago::PaywayV2::Credentials::Purchase)

      expect(payment_method.authorize(nil, nil, payment.gateway_options)).to be_success
      expect(posts.first[:body]['purchase_type']).to eq 'pre-auth'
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

    it 'skips removed and expired items, and an order in another currency' do
      saved
      create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method, state: 'removed')
      create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method, expires_at: 1.day.ago)

      expect(payment_method.reusable_sources(order)).to contain_exactly(saved)
      expect(payment_method.reusable_sources(order.tap { |o| o.currency = 'KHR' })).to eq []
    end

    it 'returns nothing for a method that saves no items' do
      payment_method.update!(preferred_credentials_on_file_kind: nil)

      expect(payment_method.reusable_sources(order)).to eq []
    end
  end

  describe 'saved accounts and cards' do
    it 'offers the link kind set in admin, and none when it is blank' do
      expect(payment_method.payment_source_link_kind).to eq 'account'
      expect(described_class.new.payment_source_link_kind).to be_nil
    end

    it 'still supports saved items with no kind set, so items linked earlier keep syncing' do
      expect(described_class.new.support_payment_sources?).to be true
    end

    it 'runs its own services for linking, its link page, activating, renewing and removing' do
      user = create(:user)
      source = create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method)
      attempt = { user_id: user.id, request_id: 'R1' }

      classes = [
        Vpago::PaymentSources::PaywayV2::StartLink, Vpago::PaymentSources::PaywayV2::BuildLinkPage,
        Vpago::PaymentSources::PaywayV2::Activate, Vpago::PaymentSources::PaywayV2::StartRenew,
        Vpago::PaymentSources::PaywayV2::Remove
      ]
      services = classes.to_h do |klass|
        service = instance_double(klass)
        allow(klass).to receive(:new).and_return(service)
        [klass, service]
      end

      expect(services[Vpago::PaymentSources::PaywayV2::StartLink]).to receive(:call).with(payment_method: payment_method, user: user, platform: 'web')
      expect(services[Vpago::PaymentSources::PaywayV2::BuildLinkPage]).to receive(:call).with(payment_method: payment_method, attempt: attempt, link_token: 'LT')
      expect(services[Vpago::PaymentSources::PaywayV2::Activate]).to receive(:call).with(payment_method: payment_method, attempt: attempt)
      expect(services[Vpago::PaymentSources::PaywayV2::StartRenew]).to receive(:call).with(payment_source: source, platform: 'ios')
      expect(services[Vpago::PaymentSources::PaywayV2::Remove]).to receive(:call).with(payment_source: source)

      payment_method.start_payment_source_link(user: user, platform: 'web')
      payment_method.build_payment_source_link_page(attempt: attempt, link_token: 'LT')
      payment_method.activate_payment_source(attempt)
      payment_method.renew_payment_source(source, platform: 'ios')
      payment_method.remove_payment_source(source)
    end

    it 'is not offered by gateways without saved items' do
      expect(create(:payway_gateway).support_payment_sources?).to be false
    end
  end

  describe '#credentials_currency' do
    it 'is USD when left blank, so the admin form shows nothing on a new method' do
      expect(described_class.new.preferred_credentials_currency).to be_nil
      expect(payment_method.credentials_currency).to eq 'USD'
    end

    it 'uses the value set in admin' do
      payment_method.update!(preferred_credentials_currency: 'KHR')

      expect(payment_method.credentials_currency).to eq 'KHR'
    end

    it 'rejects an unknown currency on a linking method' do
      payment_method.preferred_credentials_currency = 'EUR'

      expect(payment_method).not_to be_valid
    end
  end
end
