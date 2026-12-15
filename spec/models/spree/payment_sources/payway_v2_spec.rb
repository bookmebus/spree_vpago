require 'spec_helper'

RSpec.describe Spree::PaymentSources::PaywayV2 do
  let(:user) { create(:user) }

  describe 'validations' do
    it 'requires a known kind and state' do
      source = build(:payway_v2_saved_payment_source, kind: 'wallet', state: 'pending')

      expect(source).not_to be_valid
      expect(source.errors.attribute_names).to include(:kind, :state)
    end

    it 'requires the PayWay token' do
      source = build(:payway_v2_saved_payment_source, gateway_payment_profile_id: nil)

      expect(source).not_to be_valid
    end
  end

  describe 'token readers' do
    subject(:source) { build(:payway_v2_saved_payment_source, gateway_payment_profile_id: 'PWT123') }

    it 'reads the token, customer and display data' do
      expect(source.pwt).to eq 'PWT123'
      expect(source.ctid).to eq 'BMPctid0001'
      expect(source.token_flag).to eq 'CITI_FLEX'
      expect(source.masked_number).to eq '*****1481'
      expect(source.currency).to eq 'USD'
    end
  end

  describe 'token encryption' do
    it 'stores the PayWay token encrypted, and still finds and reads it as plain text' do
      source = create(:payway_v2_saved_payment_source, gateway_payment_profile_id: 'PWT123')

      stored = described_class.connection.select_value("SELECT gateway_payment_profile_id FROM spree_payment_sources WHERE id = #{source.id}")
      expect(stored).not_to include('PWT123')
      expect(described_class.find_by(gateway_payment_profile_id: 'PWT123')).to eq source
      expect(source.reload.pwt).to eq 'PWT123'
    end

    it 'still refuses the same token twice' do
      create(:payway_v2_saved_payment_source, gateway_payment_profile_id: 'PWT123')

      expect(build(:payway_v2_saved_payment_source, gateway_payment_profile_id: 'PWT123')).not_to be_valid
    end
  end

  describe '#expired? and #usable?' do
    it 'is usable while active and not past expires_at' do
      source = build(:payway_v2_saved_payment_source, expires_at: 1.day.from_now)

      expect(source.expired?).to be false
      expect(source.usable?).to be true
    end

    it 'expires once expires_at passes' do
      source = build(:payway_v2_saved_payment_source, expires_at: 1.minute.ago)

      expect(source.expired?).to be true
      expect(source.usable?).to be false
    end

    it 'never expires a card without expires_at' do
      source = build(:payway_v2_saved_payment_source, :card)

      expect(source.expired?).to be false
      expect(source.renewable?).to be false
    end

    it 'is not usable once removed' do
      source = build(:payway_v2_saved_payment_source, state: 'removed')

      expect(source.usable?).to be false
      expect(source.renewable?).to be false
    end
  end

  describe '.usable' do
    it 'keeps active, unexpired items only' do
      usable = create(:payway_v2_saved_payment_source, user: user)
      card = create(:payway_v2_saved_payment_source, :card, user: user)
      create(:payway_v2_saved_payment_source, user: user, expires_at: 1.day.ago)
      create(:payway_v2_saved_payment_source, user: user, state: 'removed')

      expect(described_class.usable).to contain_exactly(usable, card)
    end
  end

  describe '#extend_expiry_after_payment!' do
    it 'never shortens an expiry a renewal pushed further out' do
      source = create(:payway_v2_saved_payment_source, user: user, expires_at: 120.days.from_now)

      expect { source.extend_expiry_after_payment! }.not_to(change { source.reload.expires_at })
    end

    it 'leaves a card without expiry alone' do
      source = create(:payway_v2_saved_payment_source, :card, user: user)

      source.extend_expiry_after_payment!

      expect(source.reload.expires_at).to be_nil
    end
  end

  describe '#mark_removed!' do
    it 'removes the item and drops its default flag' do
      source = create(:payway_v2_saved_payment_source, user: user, is_default: true)

      source.mark_removed!

      expect(source.reload).to have_attributes(state: 'removed', is_default: false)
    end
  end

  describe '#apply_token_details!' do
    it 'hands the default on when ABA reports the default frozen, so checkout never preselects it' do
      source = create(:payway_v2_saved_payment_source, user: user, is_default: true, created_at: 2.days.ago)
      other = create(:payway_v2_saved_payment_source, :card, user: user)

      source.apply_token_details!(instance_double(Vpago::PaywayV2::Credentials::TokenDetails, token_removed?: false, token_frozen?: true))

      expect(source.reload).to have_attributes(state: 'frozen', is_default: false)
      expect(other.reload.is_default).to be true
    end
  end
end
