require 'spec_helper'

RSpec.describe Vpago::PaymentSources::PaywayV2::Activate do
  let(:user) { create(:user) }
  let(:payment_method) { create(:payway_v2_gateway, preferred_credentials_on_file_kind: 'account') }
  let(:ctid) { Vpago::PaymentSources::PaywayV2::FindOrCreateCtid.call(user: user).value[:ctid] }
  let(:attempt) { { user_id: user.id, payment_method_id: payment_method.id, kind: 'account', request_id: 'R123456789' } }

  def stub_token_details(**options)
    stub_credentials_client(Vpago::PaywayV2::Credentials::TokenDetails, response_body: token_details_body(**options))
  end

  context 'when ABA has issued the token' do
    before { stub_token_details(pwt: 'PWT0001', ctid: ctid) }

    it 'saves the item from what Get token details returns' do
      result = described_class.call(payment_method: payment_method, attempt: attempt)

      expect(result).to be_success
      source = result.value[:payment_source]
      expect(source).to have_attributes(user_id: user.id, payment_method_id: payment_method.id, kind: 'account', state: 'active', pwt: 'PWT0001', ctid: ctid, masked_number: '*****1481', is_default: true)
      expect(source.expires_at).to be_within(1.second).of(Time.zone.parse('2027-03-10T15:47:38+07:00'))
      expect(result.value[:created]).to be true
    end

    it 'asks ABA for the attempt request_id' do
      posts = stub_token_details(pwt: 'PWT0001', ctid: ctid)
      described_class.call(payment_method: payment_method, attempt: attempt)

      expect(posts.first[:body]['request_id']).to eq 'R123456789'
    end

    it 'is idempotent when the callback and confirm both run' do
      first = described_class.call(payment_method: payment_method, attempt: attempt).value[:payment_source]
      second = described_class.call(payment_method: payment_method, attempt: attempt.stringify_keys)

      expect(second).to be_success
      expect(second.value).to include(payment_source: first, created: false)
      expect(Spree::PaymentSources::PaywayV2.count).to eq 1
    end

    it 'does not make a second item the default' do
      create(:payway_v2_saved_payment_source, user: user, is_default: true)

      expect(described_class.call(payment_method: payment_method, attempt: attempt).value[:payment_source].is_default).to be false
    end
  end

  it "takes the kind from the attempt, whatever ABA calls the token's type" do
    stub_token_details(pwt: 'PWT0001', ctid: ctid, type: 'SAVINGS')

    expect(described_class.call(payment_method: payment_method, attempt: attempt).value[:payment_source].kind).to eq 'account'
  end

  it 'reports a pending link while ABA has no token for the request yet' do
    stub_credentials_client(Vpago::PaywayV2::Credentials::TokenDetails, response_body: { status: { code: '00' }, data: {} })

    result = described_class.call(payment_method: payment_method, attempt: attempt)

    expect(result).to be_failure
    expect(result.error.value).to eq Vpago::PaymentSources::TOKEN_NOT_ISSUED
  end

  it "rejects a token issued to another user's ctid" do
    stub_token_details(pwt: 'PWT0001', ctid: 'BMPsomeoneelse0001')

    result = described_class.call(payment_method: payment_method, attempt: attempt)

    expect(result.error.value).to eq :ctid_mismatch
    expect(Spree::PaymentSources::PaywayV2.count).to eq 0
  end

  it 'does not bring back a removed token' do
    create(:payway_v2_saved_payment_source, user: user, gateway_payment_profile_id: 'PWT0001', state: 'removed')
    stub_token_details(pwt: 'PWT0001', ctid: ctid)

    expect(described_class.call(payment_method: payment_method, attempt: attempt).error.value).to eq :token_unavailable
  end

  it 'does not save a token ABA reports as removed' do
    stub_token_details(pwt: 'PWT0001', ctid: ctid, status: 0)

    expect(described_class.call(payment_method: payment_method, attempt: attempt).error.value).to eq :token_unavailable
    expect(Spree::PaymentSources::PaywayV2.count).to eq 0
  end

  it 'reports a network error as retryable' do
    stub_credentials_client(Vpago::PaywayV2::Credentials::TokenDetails, error: Faraday::TimeoutError.new('timeout'))

    expect(described_class.call(payment_method: payment_method, attempt: attempt).error.value).to eq Vpago::PaymentSources::CONNECTION_FAILED
  end

  describe 'renewal' do
    let!(:source) { create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method, gateway_payment_profile_id: 'PWT0001', expires_at: 2.days.ago, private_metadata: { 'ctid' => ctid }) }
    let(:renew_attempt) { attempt.merge(payment_source_id: source.id, previous_expires_at: source.expires_at.to_i) }

    it 'saves the new expiry' do
      stub_token_details(pwt: 'PWT0001', ctid: ctid, expired_at: '2027-06-01T10:00:00+07:00')

      result = described_class.call(payment_method: payment_method, attempt: renew_attempt)

      expect(result).to be_success
      expect(source.reload.expires_at).to be_within(1.second).of(Time.zone.parse('2027-06-01T10:00:00+07:00'))
      expect(source).not_to be_expired
    end

    it 'waits while ABA still reports the expiry the renewal started from' do
      stub_token_details(pwt: 'PWT0001', ctid: ctid, expired_at: source.expires_at.iso8601)

      result = described_class.call(payment_method: payment_method, attempt: renew_attempt)

      expect(Vpago::PaymentSources.pending?(result)).to be true
      expect(source.reload).to be_expired
    end

    it 'rejects a request that renewed a different token' do
      stub_token_details(pwt: 'PWT9999', ctid: ctid)

      expect(described_class.call(payment_method: payment_method, attempt: renew_attempt).error.value).to eq :pwt_mismatch
    end

    it "checks the item's own ctid, so a newer ctid on the user doesn't block it" do
      user.update_column(:private_metadata, { 'payway_ctid' => 'BMPnewerctid0001' })
      stub_token_details(pwt: 'PWT0001', ctid: ctid, expired_at: '2027-06-01T10:00:00+07:00')

      expect(described_class.call(payment_method: payment_method, attempt: renew_attempt)).to be_success
    end
  end

  describe 'a change the customer made in ABA Mobile' do
    let!(:source) { create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method, gateway_payment_profile_id: 'PWT0001', is_default: true, created_at: 2.days.ago, private_metadata: { 'ctid' => ctid }) }
    let(:pushback_attempt) { attempt.merge(payment_source_id: source.id) }

    it 'marks a removed token removed and hands the default to the next item' do
      other = create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method, is_default: false)
      stub_token_details(pwt: 'PWT0001', ctid: ctid, status: 0)

      expect(described_class.call(payment_method: payment_method, attempt: pushback_attempt)).to be_success
      expect(source.reload).to have_attributes(state: 'removed', is_default: false)
      expect(other.reload.is_default).to be true
    end

    it 'removes the item when ABA reports the token removed without its pwt' do
      stub_token_details(pwt: nil, ctid: nil, status: 0)

      expect(described_class.call(payment_method: payment_method, attempt: pushback_attempt)).to be_success
      expect(source.reload.state).to eq 'removed'
    end

    it 'leaves the item alone when ABA answers without a token or a status' do
      stub_credentials_client(Vpago::PaywayV2::Credentials::TokenDetails, response_body: { status: { code: '00' }, data: {} })

      expect(described_class.call(payment_method: payment_method, attempt: pushback_attempt).error.value).to eq Vpago::PaymentSources::TOKEN_NOT_ISSUED
      expect(source.reload.state).to eq 'active'
    end

    it 'freezes a frozen token so checkout no longer offers it' do
      stub_token_details(pwt: 'PWT0001', ctid: ctid, status: 2)

      described_class.call(payment_method: payment_method, attempt: pushback_attempt)

      expect(source.reload.state).to eq 'frozen'
      expect(Spree::PaymentSources::PaywayV2.usable).not_to include(source)
      expect(Spree::PaymentSources::PaywayV2.linked).to include(source)
    end

    it 'makes an unfrozen token active again' do
      source.update!(state: 'frozen')
      stub_token_details(pwt: 'PWT0001', ctid: ctid, status: 1)

      described_class.call(payment_method: payment_method, attempt: pushback_attempt)

      expect(source.reload.state).to eq 'active'
    end

    it 'ignores an item already removed in BookMe+' do
      source.update!(state: 'removed')
      stub_token_details(pwt: 'PWT0001', ctid: ctid, status: 1)

      expect(described_class.call(payment_method: payment_method, attempt: pushback_attempt).error.value).to eq :payment_source_not_found
      expect(source.reload.state).to eq 'removed'
    end
  end
end
