require 'spec_helper'

RSpec.describe Vpago::PaymentSources::PaywayV2::CheckLink do
  let(:user) { create(:user) }
  let(:payment_method) { create(:payway_v2_gateway, preferred_credentials_on_file_kind: 'account') }
  let(:ctid) { Vpago::PaymentSources::PaywayV2::FindOrCreateCtid.call(user: user).value[:ctid] }
  let(:attempt) { { user_id: user.id, payment_method_id: payment_method.id, kind: 'account', request_id: 'R123456789' } }

  def stub_token_details(**options)
    stub_credentials_client(Vpago::PaywayV2::Credentials::TokenDetails, response_body: token_details_body(**options))
  end

  it 'reports linked once ABA has issued the token, without saving the item' do
    stub_token_details(pwt: 'PWT0001', ctid: ctid)

    result = described_class.call(payment_method: payment_method, attempt: attempt)

    expect(result).to be_success
    expect(result.value).to eq(status: :linked)
    expect(Spree::PaymentSources::PaywayV2.count).to eq 0
  end

  it 'is pending until the customer approves' do
    stub_credentials_client(Vpago::PaywayV2::Credentials::TokenDetails, response_body: { status: { code: '00' }, data: {} })

    result = described_class.call(payment_method: payment_method, attempt: attempt)

    expect(Vpago::PaymentSources.pending?(result)).to be true
  end

  it 'is pending while ABA still reports the old expiry of a renewal' do
    source = create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method)
    stub_token_details(pwt: source.pwt, ctid: source.ctid, expired_at: source.expires_at.iso8601)

    result = described_class.call(payment_method: payment_method, attempt: attempt.merge(payment_source_id: source.id, previous_expires_at: source.expires_at.to_i))

    expect(Vpago::PaymentSources.pending?(result)).to be true
  end

  it 'is pending when PayWay cannot be reached' do
    allow_any_instance_of(Vpago::PaywayV2::Credentials::TokenDetails).to receive(:call).and_raise(Faraday::ConnectionFailed, 'down')

    result = described_class.call(payment_method: payment_method, attempt: attempt)

    expect(result.error.value).to eq Vpago::PaymentSources::CONNECTION_FAILED
  end
end
