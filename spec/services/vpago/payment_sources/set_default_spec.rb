require 'spec_helper'

RSpec.describe Vpago::PaymentSources::SetDefault do
  let(:user) { create(:user) }
  let!(:current_default) { create(:payway_v2_saved_payment_source, user: user, is_default: true) }

  it "moves the default from the user's other item" do
    card = create(:payway_v2_saved_payment_source, :card, user: user)

    expect(described_class.call(payment_source: card)).to be_success
    expect(card.reload.is_default).to be true
    expect(current_default.reload.is_default).to be false
  end

  it 'refuses a frozen item, which cannot pay' do
    frozen = create(:payway_v2_saved_payment_source, user: user, state: 'frozen')

    expect(described_class.call(payment_source: frozen).error.value).to eq :not_usable
    expect(current_default.reload.is_default).to be true
  end

  it 'refuses an expired item, which cannot pay either' do
    expired = create(:payway_v2_saved_payment_source, user: user, expires_at: 1.day.ago)

    expect(described_class.call(payment_source: expired).error.value).to eq :not_usable
    expect(current_default.reload.is_default).to be true
  end
end
