require 'spec_helper'

RSpec.describe Vpago::PaymentSources::Urls do
  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('PAYMENT_BASE_URL').and_return('https://staging-server.bookme.plus')
  end

  it 'builds the account-level pages on PAYMENT_BASE_URL' do
    expect(described_class.link_status_url('abc')).to eq 'https://staging-server.bookme.plus/vpago_payment_sources/link_status?token=abc'
    expect(described_class.link_success_url).to eq 'https://staging-server.bookme.plus/vpago_payment_sources/link_success'
    expect(described_class.callback_url('abc')).to eq 'https://staging-server.bookme.plus/vpago_payment_sources/callback?token=abc'
  end

  it "carries the request's locale to the link page, which has no signed-in user" do
    I18n.with_locale(:km) do
      expect(described_class.link_url('abc')).to eq 'https://staging-server.bookme.plus/vpago_payment_sources/link?locale=km&token=abc'
    end
  end
end
