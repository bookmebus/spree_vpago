require 'spec_helper'

RSpec.describe Vpago::PaymentSources::UsableForOrder do
  let(:user) { create(:user) }
  let(:order) { create(:order, user: user, currency: 'USD') }
  let(:payment_method) { create(:payway_v2_gateway, preferred_credentials_on_file_kind: 'account') }
  let!(:usable) { create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method) }

  before { allow(order).to receive(:available_payment_methods).and_return([payment_method]) }

  subject(:sources) { described_class.new(user: user, order: order).call }

  it 'returns active, unexpired items linked through the order payment methods' do
    create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method, state: 'removed')
    create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method, expires_at: 1.day.ago)
    create(:payway_v2_saved_payment_source, user: user)

    expect(sources).to contain_exactly(usable)
  end

  it 'returns nothing for an order in another currency' do
    order.currency = 'KHR'

    expect(sources).to be_empty
  end

  it 'returns nothing when no order payment method saves items' do
    payment_method.update!(preferred_credentials_on_file_kind: nil)

    expect(sources).to be_empty
  end
end
