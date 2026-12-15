require 'spec_helper'

RSpec.describe Spree::VpagoPaymentsController, type: :request do
  let(:order) { create(:order, number: 'R131576461') }
  let(:payment) { create(:payway_v2_payment, number: 'PJ0MYD2Y', order: order) }
  let(:checkout) { Vpago::PaywayV2::Checkout.new(payment) }

  describe 'POST #process_payment' do
    context 'when request from ABA (return)' do
      let(:params) { { tran_id: payment.number, return_params: checkout.return_params } }

      it 'find payment with return params & enqueues the PaymentProcessorJob' do
        expect {
          post '/vpago_payments/process_payment', params: params
        }.to have_enqueued_job(Vpago::PaymentProcessorJob).with(payment_number: payment.number)
      end
    end

    context 'when the order is already paid' do
      let(:params) { { tran_id: payment.number, return_params: checkout.return_params } }

      it 'does not process the checkout payment again' do
        payment.update_columns(amount: order.total, state: 'completed')

        expect {
          post '/vpago_payments/process_payment', params: params
        }.not_to have_enqueued_job(Vpago::PaymentProcessorJob)
      end
    end

    # A payment on an already-complete order (a reschedule balance) is processed until its own work is done,
    # whatever the order says.
    context "when the payment's adapter has work left on an already-paid order" do
      let(:params) { { tran_id: payment.number, return_params: checkout.return_params } }

      before do
        order.update_columns(state: 'complete', completed_at: Time.current)
        payment.update_columns(adapter_class: 'Vpago::SpecSupport::WorkAdapter', amount: order.total, state: 'completed')
      end

      it 'processes the payment' do
        expect {
          post '/vpago_payments/process_payment', params: params
        }.to have_enqueued_job(Vpago::PaymentProcessorJob).with(payment_number: payment.number)
      end

      it 'does not process it again once the work is done' do
        payment.payment_adapter.complete!

        expect {
          post '/vpago_payments/process_payment', params: params
        }.not_to have_enqueued_job(Vpago::PaymentProcessorJob)
      end
    end

    context 'when in reviewing mode with payway_v2' do
      let(:params) { { tran_id: payment.number, return_params: checkout.return_params } }

      context 'and request is from external server (bank)' do
        before do
          payment.payment_method.update!(preferred_reviewing_mode: true)
        end

        it 'does not enqueue PaymentProcessorJob' do
          expect {
            post '/vpago_payments/process_payment', params: params
          }.not_to have_enqueued_job(Vpago::PaymentProcessorJob)
        end

        it 'returns status ok' do
          post '/vpago_payments/process_payment', params: params

          expect(response).to have_http_status(:ok)
          expect(JSON.parse(response.body)).to eq({ 'status' => 'ok' })
        end
      end

      context 'and request is from internal client' do
        let(:params_with_internal_client) { { tran_id: payment.number, return_params: checkout.return_params, internal_client: 'true' } }

        before do
          payment.payment_method.update!(preferred_reviewing_mode: true)
        end

        it 'enqueues PaymentProcessorJob' do
          expect {
            post '/vpago_payments/process_payment', params: params_with_internal_client
          }.to have_enqueued_job(Vpago::PaymentProcessorJob).with(payment_number: payment.number)
        end
      end
    end
  end

  describe 'GET #checkout' do
    let(:params) { { order_number: order.number, payment_number: payment.number, order_jwt_token: checkout.order_jwt_token } }

    it 'skips the form for a saved ABA account or card, which is charged server-side' do
      saved = create(:payway_v2_saved_payment_source, user: order.user || create(:user), payment_method: payment.payment_method)
      payment.source.update!(saved_payment_source: saved)

      get '/vpago_payments/checkout', params: params

      expect(response).to redirect_to(payment.processing_url)
    end
  end

  describe 'GET #check_transaction' do
    let(:params) do
      {
        order_number: order.number,
        payment_number: payment.number,
        order_jwt_token: checkout.order_jwt_token
      }
    end

    context 'when the gateway times out' do
      before do
        allow_any_instance_of(Spree::Gateway::PaywayV2).to receive(:check_transaction).and_raise(Faraday::TimeoutError)
      end

      it 'returns a pending status instead of an error' do
        get '/vpago_payments/check_transaction', params: params

        expect(response).to have_http_status(:ok)
        expect(JSON.parse(response.body)).to eq({ 'status' => 'pending' })
      end
    end

    context 'when the gateway connection fails' do
      before do
        allow_any_instance_of(Spree::Gateway::PaywayV2).to receive(:check_transaction).and_raise(Faraday::ConnectionFailed, 'connection reset')
      end

      it 'returns a pending status instead of an error' do
        get '/vpago_payments/check_transaction', params: params

        expect(response).to have_http_status(:ok)
        expect(JSON.parse(response.body)).to eq({ 'status' => 'pending' })
      end
    end
  end

  describe 'GET #processing' do
    let(:params) do
      {
        order_number: order.number,
        payment_number: payment.number,
        order_jwt_token: checkout.order_jwt_token
      }
    end

    # A completed order redirects straight to success, which exercises the
    # filters without rendering the Firebase-backed processing page.
    before { order.update_columns(state: 'complete', completed_at: Time.current) }

    it 'drops X-Frame-Options so other origins can embed the page' do
      get '/vpago_payments/processing', params: params

      expect(response).to have_http_status(:redirect)
      expect(response.headers['X-Frame-Options']).to be_nil
    end

    context 'when the payment is a pre-auth hold that is not captured yet' do
      before do
        payment.payment_method.update!(enable_pre_auth: true, preferred_public_key: 'public-key')
        payment.update_columns(state: 'pending')
        # The page renders the Firestore path to listen on, which needs Firebase credentials.
        allow_any_instance_of(Vpago::UserInformers::Firebase).to receive(:document_reference_path).and_return('/statuses/cart/2026-10-30/R131576461')
      end

      it 'stays on the processing page instead of redirecting to success' do
        get '/vpago_payments/processing', params: params

        expect(response).to have_http_status(:ok)
        expect(response).to render_template('spree/vpago_shared/processing')
      end

      it 'redirects to success once captured' do
        payment.update_columns(state: 'completed')

        get '/vpago_payments/processing', params: params

        expect(response).to redirect_to(payment.success_url)
      end
    end

    context "when the payment's adapter has work left on an already-complete order" do
      before do
        payment.update_columns(adapter_class: 'Vpago::SpecSupport::WorkAdapter')
        allow_any_instance_of(Vpago::UserInformers::Firebase).to receive(:document_reference_path).and_return('/statuses/cart/2026-12-01/PJ0MYD2Y')
      end

      it 'stays on the processing page instead of reporting the complete order as success' do
        get '/vpago_payments/processing', params: params

        expect(response).to have_http_status(:ok)
        expect(response).to render_template('spree/vpago_shared/processing')
      end

      it 'redirects to success once the work is done' do
        payment.payment_adapter.complete!

        get '/vpago_payments/processing', params: params

        expect(response).to redirect_to(payment.success_url)
      end
    end
  end

  describe 'GET #success' do
    let(:params) do
      {
        order_number: order.number,
        payment_number: payment.number,
        order_jwt_token: checkout.order_jwt_token
      }
    end

    before { order.update_columns(state: 'complete', completed_at: Time.current) }

    # processing redirects here without rendering once the order is complete, so
    # this is the only page that tells an embedding modal to close.
    it 'posts order_is_completed to the embedding window' do
      get '/vpago_payments/success', params: params

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('window.parent.postMessage("order_is_completed", "*")')
    end

    it "refuses while the payment's adapter has work left, even though the order is complete" do
      payment.update_columns(adapter_class: 'Vpago::SpecSupport::WorkAdapter')

      get '/vpago_payments/success', params: params

      expect(response.body).not_to include('order_is_completed')
      expect(response).to have_http_status(:not_found)
    end
  end
end
