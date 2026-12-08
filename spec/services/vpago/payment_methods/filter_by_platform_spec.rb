require 'spec_helper'

RSpec.describe Vpago::PaymentMethods::FilterByPlatform do
  let(:everywhere) { build(:check_payment_method, name: 'Everywhere') }
  let(:google_pay) { build(:check_payment_method, name: 'Google Pay', platforms: %w[android web]) }

  def filter(platform)
    described_class.new(payment_methods: [everywhere, google_pay], platform: platform).execute
  end

  it 'keeps a restricted method on a set platform' do
    expect(filter('android')).to contain_exactly(everywhere, google_pay)
  end

  it 'matches the platform case-insensitively' do
    expect(filter('WEB')).to contain_exactly(everywhere, google_pay)
  end

  it 'drops a restricted method on another platform' do
    expect(filter('ios')).to contain_exactly(everywhere)
  end

  it 'drops a restricted method when no or an unknown platform is sent' do
    expect(filter(nil)).to contain_exactly(everywhere)
    expect(filter('windows')).to contain_exactly(everywhere)
  end
end
