require 'spec_helper'

RSpec.describe Vpago::PaymentSources::PaywayV2::StartRenew do
  let(:source) { create(:payway_v2_saved_payment_source, expires_at: 3.days.from_now) }

  it 'asks ABA to renew and returns a link token that renews this item' do
    posts = stub_credentials_client(Vpago::PaywayV2::Credentials::Renew, response_body: { status: { code: '00' }, deeplink: 'abamobilebank://renew' })

    result = described_class.call(payment_source: source)

    expect(result).to be_success
    expect(result.value[:deeplink]).to eq 'abamobilebank://renew'
    expect(posts.first[:body]).to include('pwt' => source.pwt, 'ctid' => source.ctid)
    expect(Vpago::PaymentSources::LinkToken.decode(result.value[:link_token])).to include(
      payment_source_id: source.id, request_id: posts.first[:body]['request_id'], previous_expires_at: source.expires_at.to_i
    )
  end

  it 'refuses a card' do
    card = create(:payway_v2_saved_payment_source, :card)

    expect(described_class.call(payment_source: card).error.value).to eq :not_renewable
  end
end
