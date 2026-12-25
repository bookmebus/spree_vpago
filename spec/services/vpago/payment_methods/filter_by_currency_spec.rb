require 'spec_helper'

RSpec.describe Vpago::PaymentMethods::FilterByCurrency do
  let(:usd_only) { build(:payway_v2_gateway, name: 'PayWay USD', supported_currencies: %w[USD]) }
  let(:dual_currency) { build(:payway_v2_gateway, name: 'PayWay Dual', supported_currencies: %w[USD KHR]) }
  let(:cash_on) { build(:cash_on_payment_method, name: 'Cash On') }

  def filter(currency)
    described_class.new(payment_methods: [usd_only, dual_currency, cash_on], currency: currency).execute
  end

  it 'keeps only payment methods supporting KHR' do
    expect(filter('KHR')).to contain_exactly(dual_currency, cash_on)
  end

  it 'matches the currency case-insensitively' do
    expect(filter(' khr ')).to contain_exactly(dual_currency, cash_on)
  end

  it 'keeps all USD-supporting payment methods for USD' do
    expect(filter('USD')).to contain_exactly(usd_only, dual_currency, cash_on)
  end

  it 'returns all payment methods unmodified when currency is blank' do
    expect(filter(nil)).to contain_exactly(usd_only, dual_currency, cash_on)
    expect(filter('  ')).to contain_exactly(usd_only, dual_currency, cash_on)
  end

  it 'returns no payment methods for an unknown currency code' do
    expect(filter('INVALID')).to eq([])
  end
end
