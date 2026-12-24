require 'spec_helper'

RSpec.describe Vpago::PaymentSources::PaywayV2::StartLink do
  let(:user) { create(:user) }
  let(:account_method) { create(:payway_v2_gateway, preferred_credentials_on_file_kind: 'account') }
  let(:card_method) { create(:payway_v2_gateway, preferred_credentials_on_file_kind: 'card') }

  it 'returns the link page and a link token for this attempt, without calling PayWay yet' do
    expect(Vpago::PaywayV2::Credentials::LinkAccount).not_to receive(:new)

    result = described_class.call(payment_method: account_method, user: user, platform: 'android')

    expect(result).to be_success
    expect(result.value).to include(kind: 'account', link_url: start_with('http://localhost:4000/vpago_payment_sources/link?'))
    expect(Vpago::PaymentSources::LinkToken.decode(result.value[:link_token])).to include(
      user_id: user.id, payment_method_id: account_method.id, kind: 'account', request_id: be_present, platform: 'android'
    )
  end

  it "stores the user's ctid here, so the link page (a GET) only reads it" do
    described_class.call(payment_method: account_method, user: user)

    expect(Vpago::PaymentSources::PaywayV2::FindOrCreateCtid.stored_ctid(user.reload)).to start_with('BMP')
  end

  it 'links a card through the same page' do
    result = described_class.call(payment_method: card_method, user: user, platform: 'web')

    expect(result.value[:link_url]).to include('/vpago_payment_sources/link?')
    expect(Vpago::PaymentSources::LinkToken.decode(result.value[:link_token])).to include(kind: 'card', platform: 'web')
  end
end
