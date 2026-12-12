require 'spec_helper'

RSpec.describe Vpago::PaymentSources::RemoveAllForUser do
  let(:user) { create(:user) }
  let!(:account) { create(:payway_v2_saved_payment_source, user: user) }
  let!(:card) { create(:payway_v2_saved_payment_source, :card, user: user) }
  let!(:frozen_card) { create(:payway_v2_saved_payment_source, :card, user: user, state: 'frozen') }
  let!(:someone_elses) { create(:payway_v2_saved_payment_source) }

  it "removes every linked item of the user, frozen ones included, and only theirs" do
    posts = stub_credentials_client(Vpago::PaywayV2::Credentials::Remove)

    expect(described_class.call(user_id: user.id)).to be_success
    expect([account.reload, card.reload, frozen_card.reload]).to all(be_removed)
    expect(someone_elses.reload).to be_active
    expect(posts.size).to eq 3
  end

  it 'fails while any removal could not reach ABA, so a retry repeats only those' do
    stub_credentials_client(Vpago::PaywayV2::Credentials::Remove, error: Faraday::ConnectionFailed.new('down'))

    result = described_class.call(user_id: user.id)

    expect(result).to be_failure
    expect([account.reload, card.reload]).to all(be_active)
  end
end
