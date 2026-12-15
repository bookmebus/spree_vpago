require 'spec_helper'

RSpec.describe Vpago::PaymentSources::PaywayV2::FindOrCreateCtid do
  let(:user) { create(:user) }

  it 'generates a PayWay-valid ctid and stores it on the user' do
    result = described_class.call(user: user)

    expect(result).to be_success
    expect(result.value[:ctid]).to match(/\A[A-Za-z0-9]{5,24}\z/)
    expect(user.reload.private_metadata['payway_ctid']).to eq result.value[:ctid]
  end

  it 'returns the same ctid on later calls' do
    first = described_class.call(user: user).value[:ctid]
    second = described_class.call(user: user.reload).value[:ctid]

    expect(second).to eq first
  end

  it 'keeps other private metadata' do
    user.update_column(:private_metadata, { 'other' => 'value' })

    described_class.call(user: user)

    expect(user.reload.private_metadata).to include('other' => 'value')
  end
end
