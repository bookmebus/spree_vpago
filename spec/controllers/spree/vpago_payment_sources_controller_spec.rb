require 'spec_helper'

RSpec.describe Spree::VpagoPaymentSourcesController, type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:payment_method) { create(:payway_v2_gateway, preferred_credentials_on_file_kind: 'card') }
  let(:attempt) { { user_id: user.id, payment_method_id: payment_method.id, kind: 'card', request_id: 'R123456789' } }
  let(:token) { Vpago::PaymentSources::LinkToken.generate(**attempt) }

  # StartLink stores the ctid before the page opens.
  before { Vpago::PaymentSources::PaywayV2::FindOrCreateCtid.call(user: user) }

  describe 'GET #link' do
    it "renders ABA's card form, posted as multipart from the browser" do
      get '/vpago_payment_sources/link', params: { token: token }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('enctype="multipart/form-data"')
      expect(response.body).to include('api/payment-credential/v3/cof/link-card')
      expect(response.body).to include('value="R123456789"')
    end

    context 'with an account' do
      let(:attempt) { { user_id: user.id, payment_method_id: payment_method.id, kind: 'account', request_id: 'R123456789', platform: 'web' } }

      before { stub_credentials_client(Vpago::PaywayV2::Credentials::LinkAccount, response_body: { status: { code: '00' }, deeplink: 'abamobilebank://link', qr_string: 'QR' }) }

      it 'shows the QR to scan with ABA Mobile, and waits on link_status' do
        get '/vpago_payment_sources/link', params: { token: token }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('<svg', '<strong>ABA Mobile</strong>', '/vpago_payment_sources/link_status?token=')
        expect(response.body).to include('data-link-state="checking"', 'Confirming your approval', 'data-link-state="approved"')
        expect(response.body).not_to include('abamobilebank://link')
      end

      it 'opens ABA Mobile on a phone, with the QR under it for ABA Mobile on any phone' do
        get '/vpago_payment_sources/link', params: { token: Vpago::PaymentSources::LinkToken.generate(**attempt, platform: 'ios') }

        expect(response.body).to include('abamobilebank://link', '<svg', 'on any phone and scan this code')
      end

      it 'speaks the locale the link was started in' do
        get '/vpago_payment_sources/link', params: { token: token, locale: 'km' }

        expect(response.body).to include('ភ្ជាប់គណនីរបស់អ្នក')
      end
    end

    it "shows PayWay's refusal" do
      account_token = Vpago::PaymentSources::LinkToken.generate(**attempt, kind: 'account')
      stub_credentials_client(Vpago::PaywayV2::Credentials::LinkAccount, response_body: { status: { code: '5', message: 'Invalid hash' } })

      get '/vpago_payment_sources/link', params: { token: account_token }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include('Invalid hash')
    end

    it 'refuses an expired or tampered link' do
      get '/vpago_payment_sources/link', params: { token: "#{token}x" }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include('This link has expired')
    end

    it 'refuses a link whose payment method was turned off meanwhile' do
      payment_method.update!(active: false)

      get '/vpago_payment_sources/link', params: { token: token }

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'can be framed by the web app, even when the link expired' do
      get '/vpago_payment_sources/link', params: { token: token }
      expect(response.headers['X-Frame-Options']).to be_nil

      get '/vpago_payment_sources/link', params: { token: "#{token}x" }
      expect(response.headers['X-Frame-Options']).to be_nil
    end
  end

  describe 'GET #link_status' do
    it 'reports linked once the customer approved, leaving the save to confirm' do
      allow_any_instance_of(Spree::Gateway::PaywayV2).to receive(:check_payment_source_link).with(attempt).and_return(Spree::ServiceModule::Result.new(true, {}, nil))
      expect_any_instance_of(Spree::Gateway::PaywayV2).not_to receive(:activate_payment_source)

      get '/vpago_payment_sources/link_status', params: { token: token }

      expect(response.parsed_body).to eq('status' => 'linked')
    end

    it 'reports pending while ABA has not issued the token' do
      pending_result = Spree::ServiceModule::Result.new(false, nil, Spree::ServiceModule::ResultError.new(Vpago::PaymentSources::TOKEN_NOT_ISSUED))
      allow_any_instance_of(Spree::Gateway::PaywayV2).to receive(:check_payment_source_link).and_return(pending_result)

      get '/vpago_payment_sources/link_status', params: { token: token }

      expect(response.parsed_body).to eq('status' => 'pending')
    end

    it 'reports failed for a refusal' do
      refused = Spree::ServiceModule::Result.new(false, nil, Spree::ServiceModule::ResultError.new(:ctid_mismatch))
      allow_any_instance_of(Spree::Gateway::PaywayV2).to receive(:check_payment_source_link).and_return(refused)

      get '/vpago_payment_sources/link_status', params: { token: token }

      expect(response.parsed_body).to eq('status' => 'failed')
    end

    it 'reports expired for an expired link' do
      get '/vpago_payment_sources/link_status', params: { token: "#{token}x" }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('status' => 'expired')
    end
  end

  describe 'GET #link_success' do
    it 'tells the web app, which frames it, that the link finished' do
      get '/vpago_payment_sources/link_success'

      expect(response).to have_http_status(:ok)
      expect(response.headers['X-Frame-Options']).to be_nil
      expect(response.body).to include("postMessage('payment_source_linked'")
    end
  end

  describe 'POST #callback' do
    it 'checks the attempt in a job, ignoring the body' do
      expect {
        post "/vpago_payment_sources/callback?token=#{CGI.escape(token)}", params: { payment_credential: { pwt: 'FORGED' } }, as: :json
      }.to have_enqueued_job(Vpago::PaymentSources::ActivateJob).with(attempt: attempt.stringify_keys)

      expect(response).to have_http_status(:ok)
    end

    it 'still checks an approval that comes after the link token expired' do
      token

      travel_to(2.hours.from_now) do
        expect {
          post "/vpago_payment_sources/callback?token=#{CGI.escape(token)}", as: :json
        }.to have_enqueued_job(Vpago::PaymentSources::ActivateJob).with(attempt: attempt.stringify_keys)
      end
    end

    it 'answers 200 without a job for an unknown callback' do
      expect {
        post '/vpago_payment_sources/callback', params: { request_id: 'R1', payment_credential: { pwt: 'UNKNOWN' } }, as: :json
      }.not_to have_enqueued_job(Vpago::PaymentSources::ActivateJob)

      expect(response).to have_http_status(:ok)
    end

    it 'rechecks a renewal that arrives at the pushback URL without a link token' do
      source = create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method)

      expect {
        post '/vpago_payment_sources/callback', params: { request_id: 'R777', payment_credential: { pwt: source.pwt } }, as: :json
      }.to have_enqueued_job(Vpago::PaymentSources::ActivateJob).with(
        attempt: { 'user_id' => user.id, 'payment_method_id' => payment_method.id, 'kind' => 'account', 'request_id' => 'R777', 'payment_source_id' => source.id }
      )
    end

    it 'rechecks a card, or a frozen item, changed in ABA Mobile' do
      card = create(:payway_v2_saved_payment_source, :card, user: user, payment_method: payment_method, state: 'frozen')

      expect {
        post '/vpago_payment_sources/callback', params: { request_id: 'R888', payment_credential: { pwt: card.pwt } }, as: :json
      }.to have_enqueued_job(Vpago::PaymentSources::ActivateJob).with(
        attempt: { 'user_id' => user.id, 'payment_method_id' => payment_method.id, 'kind' => 'card', 'request_id' => 'R888', 'payment_source_id' => card.id }
      )
    end

    it 'ignores an item already removed' do
      removed = create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method, state: 'removed')

      expect {
        post '/vpago_payment_sources/callback', params: { request_id: 'R999', payment_credential: { pwt: removed.pwt } }, as: :json
      }.not_to have_enqueued_job(Vpago::PaymentSources::ActivateJob)
    end
  end
end
