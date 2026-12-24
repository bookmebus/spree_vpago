require 'spec_helper'

RSpec.describe Vpago::PaymentSources::PaywayV2::StartRenew do
  let(:source) { create(:payway_v2_saved_payment_source, expires_at: 3.days.from_now) }

  it 'returns the link page and a link token that renews this item, without calling PayWay yet' do
    expect(Vpago::PaywayV2::Credentials::Renew).not_to receive(:new)

    result = described_class.call(payment_source: source, platform: 'web')

    expect(result).to be_success
    expect(result.value[:link_url]).to include('/vpago_payment_sources/link?')
    expect(Vpago::PaymentSources::LinkToken.decode(result.value[:link_token])).to include(
      payment_source_id: source.id, request_id: be_present, previous_expires_at: source.expires_at.to_i, platform: 'web'
    )
  end

  it 'refuses a card' do
    card = create(:payway_v2_saved_payment_source, :card)

    expect(described_class.call(payment_source: card).error.value).to eq :not_renewable
  end
end
