require 'spec_helper'

# Which PayWay method links an ABA account or a card, and in which currency.
RSpec.describe Spree::Gateway::PaywayV2, type: :model do
  let(:payment_method) { create(:payway_v2_gateway, preferred_credentials_on_file_kind: 'account') }

  describe 'saved accounts and cards' do
    it 'offers the link kind set in admin, and none when it is blank' do
      expect(payment_method.payment_source_link_kind).to eq 'account'
      expect(described_class.new.payment_source_link_kind).to be_nil
    end

    it 'still supports saved items with no kind set, so items linked earlier keep syncing' do
      expect(described_class.new.support_payment_sources?).to be true
    end

    it 'runs its own services for linking, activating, renewing and removing' do
      user = create(:user)
      source = create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method)
      attempt = { user_id: user.id, request_id: 'R1' }

      services = [Vpago::PaymentSources::PaywayV2::StartLink, Vpago::PaymentSources::PaywayV2::Activate, Vpago::PaymentSources::PaywayV2::StartRenew, Vpago::PaymentSources::PaywayV2::Remove].to_h do |klass|
        service = instance_double(klass)
        allow(klass).to receive(:new).and_return(service)
        [klass, service]
      end

      expect(services[Vpago::PaymentSources::PaywayV2::StartLink]).to receive(:call).with(payment_method: payment_method, user: user, platform: 'web')
      expect(services[Vpago::PaymentSources::PaywayV2::Activate]).to receive(:call).with(payment_method: payment_method, attempt: attempt)
      expect(services[Vpago::PaymentSources::PaywayV2::StartRenew]).to receive(:call).with(payment_source: source)
      expect(services[Vpago::PaymentSources::PaywayV2::Remove]).to receive(:call).with(payment_source: source)

      payment_method.start_payment_source_link(user: user, platform: 'web')
      payment_method.activate_payment_source(attempt)
      payment_method.renew_payment_source(source)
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
