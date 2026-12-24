require 'spec_helper'

# One default per customer across every gateway's saved items, not one per gateway.
RSpec.describe Vpago::PaymentSourceDecorator do
  let(:user) { create(:user) }

  # Another gateway's saved item: any Spree::PaymentSource row shares these rules.
  def other_gateway_source(**attributes)
    Spree::PaymentSource.create!(user: user, payment_method: create(:payway_gateway), gateway_payment_profile_id: SecureRandom.hex(8), **attributes)
  end

  it "makes a customer's first saved item the default, whatever its gateway" do
    other = other_gateway_source
    payway = create(:payway_v2_saved_payment_source, user: user)

    expect(other.reload.is_default).to be true
    expect(payway.reload.is_default).to be false
  end

  it 'keeps a single default per customer across gateways' do
    other = other_gateway_source
    payway = create(:payway_v2_saved_payment_source, user: user, is_default: true)
    other_user_default = create(:payway_v2_saved_payment_source, is_default: true)

    expect(other.reload.is_default).to be false
    expect(payway.reload.is_default).to be true
    expect(other_user_default.reload.is_default).to be true
  end

  it "hands a removed default to the customer's newest active item of any gateway" do
    payway = create(:payway_v2_saved_payment_source, user: user, created_at: 2.days.ago)
    other = other_gateway_source

    payway.mark_removed!

    expect(payway.reload.is_default).to be false
    expect(other.reload.is_default).to be true
  end

  it 'never hands the default to an expired item' do
    payway = create(:payway_v2_saved_payment_source, user: user, created_at: 3.days.ago)
    usable = create(:payway_v2_saved_payment_source, user: user, created_at: 2.days.ago)
    expired = create(:payway_v2_saved_payment_source, user: user, expires_at: 1.day.ago)

    payway.mark_removed!

    expect(usable.reload.is_default).to be true
    expect(expired.reload.is_default).to be false
  end

  it "makes a new item the default when the customer's other items have all expired" do
    create(:payway_v2_saved_payment_source, user: user, expires_at: 1.day.ago)

    expect(create(:payway_v2_saved_payment_source, user: user).is_default).to be true
  end

  it 'lists linked items of every gateway, and keeps only active, unexpired ones usable' do
    other = other_gateway_source
    payway = create(:payway_v2_saved_payment_source, user: user)
    expired = create(:payway_v2_saved_payment_source, user: user, expires_at: 1.day.ago)
    frozen = create(:payway_v2_saved_payment_source, user: user, state: 'frozen')
    create(:payway_v2_saved_payment_source, user: user, state: 'removed')

    expect(Spree::PaymentSource.linked).to contain_exactly(other, payway, expired, frozen)
    expect(Spree::PaymentSource.usable).to contain_exactly(other, payway)
  end

  it 'is never renewable unless its gateway says so' do
    expect(other_gateway_source).not_to be_renewable
  end
end
