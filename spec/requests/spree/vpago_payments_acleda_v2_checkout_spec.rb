require 'spec_helper'

# Renders the real checkout page for ACLEDA V2, so a template it still needs can't be deleted unnoticed.
RSpec.describe 'ACLEDA V2 checkout page', type: :request do
  let(:order) { create(:order) }
  let(:payment) { create(:acleda_v2_payment, order: order) }
  let(:params) do
    {
      order_number: order.number,
      payment_number: payment.number,
      order_jwt_token: JWT.encode({ order_number: order.number, order_id: order.id }, order.token, 'HS256')
    }
  end
  let(:gateway_params) { { merchantID: 'merchant-1', sessionid: 'session-1', transactionID: payment.number } }

  before do
    allow_any_instance_of(Vpago::AcledaV2::Checkout).to receive(:call) { |checkout| checkout }
    allow_any_instance_of(Vpago::AcledaV2::Checkout).to receive(:gateway_params).and_return(gateway_params)
    allow_any_instance_of(Vpago::AcledaV2::Checkout).to receive(:deeplink_url).and_return('acleda://pay?session=session-1')
  end

  context 'when the bank opens a session for its payment page' do
    it "renders a form that auto-posts the gateway params to the bank's payment page" do
      get '/vpago_payments/checkout', params: params.merge(platform: 'web')

      expect(response).to have_http_status(:ok)

      form = Nokogiri::HTML(response.body).at_css('form#acleda_v2_checkout_form')
      expect(form['action']).to eq payment.payment_method.preferences[:payment_page_url]
      expect(form['method']).to eq 'post'
      expect(form.css('input[type=hidden]').to_h { |input| [input['name'], input['value']] })
        .to eq gateway_params.transform_keys(&:to_s)
      expect(response.body).to include('form.submit()')
    end
  end

  context 'when the method is in deeplink mode and the request is from the app' do
    before { payment.payment_method.update!(preferred_acleda_v2_mode: 'deeplink') }

    it 'redirects to the deep link instead of rendering the form' do
      get '/vpago_payments/checkout', params: params.merge(platform: 'app')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('acleda://pay?session=session-1')
      expect(response.body).not_to include('acleda_v2_checkout_form')
    end
  end

  context 'when the bank refuses to open a session' do
    before do
      allow_any_instance_of(Vpago::AcledaV2::Checkout).to receive(:failed?).and_return(true)
      allow_any_instance_of(Vpago::AcledaV2::Checkout).to receive(:error_message).and_return('Invalid login')
    end

    it 'shows the error instead of the form' do
      get '/vpago_payments/checkout', params: params.merge(platform: 'web')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("We couldn't start your payment")
      expect(response.body).not_to include('acleda_v2_checkout_form')
    end
  end

  context 'when the bank times out' do
    before do
      allow_any_instance_of(Vpago::AcledaV2::Checkout).to receive(:call).and_call_original
      allow_any_instance_of(Vpago::AcledaV2::Checkout).to receive(:gateway_params).and_call_original
      allow_any_instance_of(Vpago::AcledaV2::Checkout).to receive(:open_session)
        .and_raise(Faraday::TimeoutError, 'execution expired')
    end

    it 'shows the error instead of crashing' do
      get '/vpago_payments/checkout', params: params.merge(platform: 'web')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("We couldn't start your payment")
      expect(response.body).not_to include('acleda_v2_checkout_form')
    end
  end
end
