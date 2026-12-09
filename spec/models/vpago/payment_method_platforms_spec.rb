require 'spec_helper'

RSpec.describe Vpago::PaymentMethodPlatforms do
  let(:payment_method) { build(:check_payment_method) }

  # Persisted contract: a renumbered bit would silently remap every saved setting.
  it 'keeps the persisted bit values' do
    expect(Spree::PaymentMethod::PLATFORM_BITS).to eq('android' => 1, 'ios' => 2, 'web' => 4)
  end

  describe '#platforms=' do
    it 'stores names as bits' do
      payment_method.platforms = %w[android web]

      expect(payment_method.preferred_platform_bits).to eq(5)
      expect(payment_method.platforms).to eq(%w[android web])
    end

    it "drops a multi-select's blank entry and stray casing" do
      payment_method.platforms = ['', ' iOS']

      expect(payment_method.platforms).to eq(%w[ios])
    end

    # Saving 0 here would lift the restriction, e.g. show Google Pay to iOS.
    it 'keeps the current platforms and fails validation on an unknown name' do
      payment_method.platforms = %w[android]
      payment_method.platforms = ['android,web']

      expect(payment_method.platforms).to eq(%w[android])
      expect(payment_method).not_to be_valid
      expect(payment_method.errors[:platforms]).to be_present
    end

    it 'saves every platform as unrestricted' do
      payment_method.platforms = %w[android ios web]

      expect(payment_method.preferred_platform_bits).to eq(0)
    end

    it 'clears to every platform when emptied' do
      payment_method.platforms = %w[android]
      payment_method.platforms = ['']

      expect(payment_method.preferred_platform_bits).to eq(0)
    end

    it 'persists through save' do
      payment_method.stores = [create(:store)]
      payment_method.platforms = %w[android]
      payment_method.save!

      expect(payment_method.reload.platforms).to eq(%w[android])
    end
  end

  describe '#available_on_platform?' do
    it 'is available everywhere when no platform is set' do
      expect(payment_method.available_on_platform?('ios')).to be true
      expect(payment_method.available_on_platform?(nil)).to be true
    end

    it 'is only available on the set platforms' do
      payment_method.platforms = %w[android web]

      expect(payment_method.available_on_platform?('android')).to be true
      expect(payment_method.available_on_platform?('web')).to be true
      expect(payment_method.available_on_platform?('ios')).to be false
    end

    # Clients that send no `platform` (vendor apps, old builds) must keep a method set to every platform.
    it 'is available everywhere when every platform bit is stored' do
      payment_method.preferred_platform_bits = Spree::PaymentMethod::KNOWN_PLATFORM_BITS

      expect(payment_method.available_on_platform?(nil)).to be true
    end

    # App builds released before the `platform` param never send one.
    it 'is not available without a platform once restricted' do
      payment_method.platforms = %w[android]

      expect(payment_method.available_on_platform?(nil)).to be false
    end
  end

  describe '.normalize_platform' do
    it { expect(Spree::PaymentMethod.normalize_platform(' Android ')).to eq('android') }
    it { expect(Spree::PaymentMethod.normalize_platform('windows')).to be_nil }
    it { expect(Spree::PaymentMethod.normalize_platform(nil)).to be_nil }
  end
end
