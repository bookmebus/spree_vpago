require 'spec_helper'

RSpec.describe Spree::VpagoPaymentSourcesController, type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:payment_method) { create(:payway_v2_gateway, preferred_credentials_on_file_kind: 'card') }
  let(:attempt) { { user_id: user.id, payment_method_id: payment_method.id, kind: 'card', request_id: 'R123456789' } }
  let(:token) { Vpago::PaymentSources::LinkToken.generate(**attempt) }

  describe 'GET #link_card' do
    it 'renders the PayWay card form, posted as multipart from the browser' do
      get '/vpago_payment_sources/link_card', params: { token: token }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('enctype="multipart/form-data"')
      expect(response.body).to include('api/payment-credential/v3/cof/link-card')
      expect(response.body).to include('value="R123456789"')
    end

    it 'refuses an expired or tampered link' do
      get '/vpago_payment_sources/link_card', params: { token: "#{token}x" }

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'can be framed by the web app, even when the link expired' do
      get '/vpago_payment_sources/link_card', params: { token: token }
      expect(response.headers['X-Frame-Options']).to be_nil

      get '/vpago_payment_sources/link_card', params: { token: "#{token}x" }
      expect(response.headers['X-Frame-Options']).to be_nil
    end

    it 'refuses a link whose payment method was turned off meanwhile' do
      payment_method.update!(active: false)

      get '/vpago_payment_sources/link_card', params: { token: token }

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'refuses an account link token' do
      get '/vpago_payment_sources/link_card', params: { token: Vpago::PaymentSources::LinkToken.generate(**attempt, kind: 'account') }

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe 'GET #link_card_done' do
    it 'can be framed by the web app' do
      get '/vpago_payment_sources/link_card_done'

      expect(response).to have_http_status(:ok)
      expect(response.headers['X-Frame-Options']).to be_nil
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
