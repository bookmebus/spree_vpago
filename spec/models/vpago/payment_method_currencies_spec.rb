require 'spec_helper'

RSpec.describe Vpago::PaymentMethodCurrencies do
  let(:store) { create(:store) }
  let(:gateway) { build(:payway_v2_gateway, stores: [store]) }
  let(:cash_on) { build(:cash_on_payment_method) }
  let(:check) { build(:check_payment_method) }
  let(:store_credit) { build(:store_credit_payment_method) }

  describe 'defaults' do
    it 'defaults bank gateways to USD only so KHR is disabled until explicitly enabled' do
      expect(gateway.preferred_supported_currencies).to eq(%w[USD])
      expect(gateway.supported_currencies).to eq(%w[USD])
      expect(gateway.supports_currency?('USD')).to be true
      expect(gateway.supports_currency?('KHR')).to be false
    end

    it 'defaults StoreCredit, CashOn, and Check to unrestricted across all currencies' do
      [cash_on, check, store_credit].each do |method|
        expect(method.supported_currencies).to eq([])
        expect(method.supports_currency?('USD')).to be true
        expect(method.supports_currency?('KHR')).to be true
        expect(method.supports_currency?('EUR')).to be true
      end
    end
  end

  describe '#supported_currencies=' do
    it 'normalizes whitespace, casing, duplicates, and hidden form blanks' do
      gateway.supported_currencies = ['', ' usd ', 'khr', 'USD', '  ']

      expect(gateway.preferred_supported_currencies).to eq(%w[USD KHR])
      expect(gateway.supported_currencies).to eq(%w[USD KHR])
      expect(gateway).to be_valid
    end

    it 'keeps the current currencies and fails validation on an unknown ISO code' do
      gateway.supported_currencies = %w[USD]
      gateway.supported_currencies = %w[USD FAKE]

      expect(gateway.supported_currencies).to eq(%w[USD])
      expect(gateway).not_to be_valid
      expect(gateway.errors[:supported_currencies]).to be_present
    end

    it 'fails validation if preferred_supported_currencies is assigned an unknown code directly' do
      gateway.preferred_supported_currencies = %w[USD NOT_A_CURRENCY]

      expect(gateway).not_to be_valid
      expect(gateway.errors[:supported_currencies]).to be_present
    end

    it 'allows emptying a bank gateway (fail-closed: supports no currencies)' do
      gateway.supported_currencies = ['']

      expect(gateway.supported_currencies).to eq([])
      expect(gateway.supports_currency?('USD')).to be false
      expect(gateway.supports_currency?('KHR')).to be false
    end

    it 'persists through save' do
      gateway.stores = [create(:store)]
      gateway.supported_currencies = %w[USD KHR]
      gateway.save!

      expect(gateway.reload.supported_currencies).to eq(%w[USD KHR])
      expect(gateway.reload.supports_currency?('KHR')).to be true
    end
  end

  describe '#supports_currency?' do
    it 'matches currencies case-insensitively' do
      gateway.supported_currencies = %w[USD KHR]

      expect(gateway.supports_currency?('khr')).to be true
      expect(gateway.supports_currency?(' usd ')).to be true
      expect(gateway.supports_currency?('EUR')).to be false
    end

    it 'returns false for blank or unknown currencies' do
      expect(gateway.supports_currency?(nil)).to be false
      expect(gateway.supports_currency?('')).to be false
      expect(gateway.supports_currency?('INVALID')).to be false
      expect(cash_on.supports_currency?(nil)).to be false
      expect(cash_on.supports_currency?('INVALID')).to be false
    end

    it 'honors explicit restrictions on StoreCredit, CashOn, and Check' do
      [cash_on, check, store_credit].each do |method|
        method.supported_currencies = %w[USD]

        expect(method.supports_currency?('USD')).to be true
        expect(method.supports_currency?('KHR')).to be false
      end
    end

    it 'returns to unrestricted on non-bank methods when cleared' do
      cash_on.supported_currencies = %w[USD]
      cash_on.supported_currencies = ['']

      expect(cash_on.supports_currency?('USD')).to be true
      expect(cash_on.supports_currency?('KHR')).to be true
    end
  end

  describe '.normalize_currency' do
    it { expect(Spree::PaymentMethod.normalize_currency(' khr ')).to eq('KHR') }
    it { expect(Spree::PaymentMethod.normalize_currency('USD')).to eq('USD') }
    it { expect(Spree::PaymentMethod.normalize_currency('XYZ')).to be_nil }
    it { expect(Spree::PaymentMethod.normalize_currency(nil)).to be_nil }
  end

  describe 'PaywayV2 wechat/alipay KHR guard' do
    %w[wechat alipay].each do |option|
      context "when preferred_payment_option is #{option}" do
        let(:payway) { build(:payway_v2_gateway, preferred_payment_option: option) }

        it 'rejects KHR in validation' do
          payway.supported_currencies = %w[USD KHR]

          expect(payway).not_to be_valid
          expect(payway.errors[:supported_currencies]).to be_present
        end

        it 'returns false from supports_currency?("KHR") even if KHR is stored in preferences' do
          payway.preferred_supported_currencies = %w[USD KHR]

          expect(payway.supports_currency?('KHR')).to be false
          expect(payway.supports_currency?('USD')).to be true
        end
      end
    end

    %w[abapay_khqr abapay_khqr_deeplink cards].each do |option|
      context "when preferred_payment_option is #{option}" do
        let(:payway) { build(:payway_v2_gateway, stores: [store], preferred_payment_option: option, supported_currencies: %w[USD KHR]) }

        it 'allows KHR' do
          expect(payway).to be_valid
          expect(payway.supports_currency?('KHR')).to be true
        end
      end
    end
  end
end
