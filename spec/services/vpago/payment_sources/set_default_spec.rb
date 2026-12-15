require 'spec_helper'

RSpec.describe Vpago::PaymentSources::SetDefault do
  let(:user) { create(:user) }
  let!(:current_default) { create(:payway_v2_saved_payment_source, user: user, default: true) }

  it "moves the default from the user's other item" do
    card = create(:payway_v2_saved_payment_source, :card, user: user)

    expect(described_class.call(payment_source: card)).to be_success
    expect(card.reload.default).to be true
    expect(current_default.reload.default).to be false
  end

  it 'refuses a frozen item, which cannot pay' do
    frozen = create(:payway_v2_saved_payment_source, user: user, state: 'frozen')

    expect(described_class.call(payment_source: frozen).error.value).to eq :not_active
    expect(current_default.reload.default).to be true
  end
end
