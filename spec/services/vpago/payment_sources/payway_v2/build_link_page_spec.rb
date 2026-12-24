require 'spec_helper'

RSpec.describe Vpago::PaymentSources::PaywayV2::BuildLinkPage do
  let(:user) { create(:user) }
  let(:payment_method) { create(:payway_v2_gateway, preferred_credentials_on_file_kind: 'account', preferred_app_scheme: 'bookmeplus') }
  let(:attempt) { { user_id: user.id, payment_method_id: payment_method.id, kind: 'account', request_id: 'R123456789', platform: 'android' } }
  let(:link_token) { Vpago::PaymentSources::LinkToken.generate(**attempt) }
  let(:link_response) { { status: { code: '00' }, deeplink: 'abamobilebank://link', qr_string: 'QR' } }

  # StartLink stores the ctid before the page opens.
  before { Vpago::PaymentSources::PaywayV2::FindOrCreateCtid.call(user: user) }

  def build(attempt = self.attempt)
    described_class.call(payment_method: payment_method, attempt: attempt, link_token: link_token)
  end

  context 'with an account' do
    it "opens ABA Mobile on a phone, which returns to the app's Payment Methods screen" do
      posts = stub_credentials_client(Vpago::PaywayV2::Credentials::LinkAccount, response_body: link_response)

      page = build.value

      expect(page).to have_attributes(template: 'link_account', deeplink: 'abamobilebank://link', qr_string: 'QR', on_phone: true, renewal: false, bank_app_name: 'ABA Mobile')
      expect(page.expires_at).to be_within(5.seconds).of(10.minutes.from_now)
      expect(posts.first[:body]['request_id']).to eq 'R123456789'
      expect(Base64.decode64(posts.first[:body]['return_deeplink'])).to include('bookmeplus://', '/account/payment-methods?link_token=')
      expect(Base64.decode64(posts.first[:body]['callback_url'])).to include('/vpago_payment_sources/callback?token=')
    end

    it 'shows the QR on web, with no app to return to' do
      posts = stub_credentials_client(Vpago::PaywayV2::Credentials::LinkAccount, response_body: link_response)

      page = build(attempt.merge(platform: 'web')).value

      expect(page.on_phone).to be false
      expect(posts.first[:body]['return_deeplink']).to be_blank
    end

    it 'shows the same QR and countdown on a reload, without asking PayWay again' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      posts = stub_credentials_client(Vpago::PaywayV2::Credentials::LinkAccount, response_body: link_response)

      first = build.value

      expect(build.value).to have_attributes(qr_string: 'QR', expires_at: first.expires_at)
      expect(posts.size).to eq 1
    end

    it 'fails with the PayWay message' do
      stub_credentials_client(Vpago::PaywayV2::Credentials::LinkAccount, response_body: { status: { code: '5', message: 'Invalid hash' } })

      expect(build.error.to_s).to eq 'Invalid hash'
    end

    it "fails as a connection problem when PayWay can't be reached" do
      stub_credentials_client(Vpago::PaywayV2::Credentials::LinkAccount, error: Faraday::ConnectionFailed.new('down'))

      expect(build.error.value).to eq Vpago::PaymentSources::CONNECTION_FAILED
    end
  end

  context 'with a renewal' do
    let(:source) { create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method) }

    it 'asks ABA to renew the item' do
      posts = stub_credentials_client(Vpago::PaywayV2::Credentials::Renew, response_body: { status: { code: '00' }, qr_string: 'QR' })

      page = build(attempt.merge(payment_source_id: source.id, platform: 'web')).value

      expect(page).to have_attributes(template: 'link_account', qr_string: 'QR', renewal: true)
      expect(posts.first[:body]).to include('pwt' => source.pwt, 'ctid' => source.ctid, 'request_id' => 'R123456789')
    end

    it "refuses an item that can't be renewed any more" do
      source.mark_removed!

      expect(build(attempt.merge(payment_source_id: source.id)).error.value).to eq :not_renewable
    end
  end

  it 'never writes a ctid, refusing an attempt StartLink did not start' do
    other = create(:user)

    result = build(attempt.merge(user_id: other.id))

    expect(result.error.value).to eq :link_token_expired
    expect(other.reload.private_metadata.to_h).not_to have_key('payway_ctid')
  end

  it "builds ABA's card form, posted by the browser, which ends on the link_success page" do
    page = build(attempt.merge(kind: 'card')).value

    expect(page.template).to eq 'link_card'
    expect(page.card_form.gateway_params[:request_id]).to eq 'R123456789'
    expect(Base64.decode64(page.card_form.gateway_params[:continue_success_url].to_s)).to include('/vpago_payment_sources/link_success')
  end

  it 'refuses a link whose user is gone' do
    expect(build(attempt.merge(user_id: 0)).error.value).to eq :link_token_expired
  end
end
