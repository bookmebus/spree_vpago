require 'spec_helper'

RSpec.describe Vpago::PaymentSources::Urls do
  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('PAYMENT_BASE_URL').and_return('https://staging-server.bookme.plus')
  end

  it 'builds the account-level pages on PAYMENT_BASE_URL' do
    expect(described_class.link_card_url('abc')).to eq 'https://staging-server.bookme.plus/vpago_payment_sources/link_card?token=abc'
    expect(described_class.callback_url('abc')).to eq 'https://staging-server.bookme.plus/vpago_payment_sources/callback?token=abc'
    expect(described_class.link_card_done_url).to eq 'https://staging-server.bookme.plus/vpago_payment_sources/link_card_done'
  end
end
