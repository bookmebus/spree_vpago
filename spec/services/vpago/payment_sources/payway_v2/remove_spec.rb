require 'spec_helper'

RSpec.describe Vpago::PaymentSources::PaywayV2::Remove do
  let(:user) { create(:user) }
  let!(:source) { create(:payway_v2_saved_payment_source, user: user, is_default: true, created_at: 1.day.ago) }

  it 'removes the token at ABA and marks the item removed' do
    posts = stub_credentials_client(Vpago::PaywayV2::Credentials::Remove)

    result = described_class.call(payment_source: source)

    expect(result).to be_success
    expect(source.reload).to be_removed
    expect(posts.first[:body]).to include('pwt' => source.pwt, 'ctid' => source.ctid)
  end

  it 'marks the item removed even when ABA reports it already gone' do
    stub_credentials_client(Vpago::PaywayV2::Credentials::Remove, response_body: { status: { code: '1', message: 'Token not found' } })

    expect(described_class.call(payment_source: source)).to be_success
    expect(source.reload).to be_removed
  end

  it 'keeps the item active when ABA could not be reached' do
    stub_credentials_client(Vpago::PaywayV2::Credentials::Remove, error: Faraday::ConnectionFailed.new('down'))

    expect(described_class.call(payment_source: source)).to be_failure
    expect(source.reload).to be_active
  end

  it 'makes the newest remaining item the default' do
    other = create(:payway_v2_saved_payment_source, :card, user: user)
    stub_credentials_client(Vpago::PaywayV2::Credentials::Remove)

    described_class.call(payment_source: source)

    expect(other.reload.is_default).to be true
    expect(source.reload.is_default).to be false
  end
end
