require 'spec_helper'

RSpec.describe Spree::Api::V2::Storefront::Account::PaymentSourcesController, type: :request do
  let(:user) { create(:user) }
  let(:store) { Spree::Store.default.persisted? ? Spree::Store.default : create(:store) }
  let(:payment_method) { create(:payway_v2_gateway, stores: [store], preferred_credentials_on_file_kind: 'account') }
  let(:base_path) { '/api/v2/storefront/account/payment_sources' }

  before do
    allow_any_instance_of(described_class).to receive(:spree_current_user).and_return(user)
    allow_any_instance_of(described_class).to receive(:current_store).and_return(store)
  end

  describe 'GET #index' do
    let!(:account) { create(:payway_v2_saved_payment_source, user: user, payment_method: payment_method, is_default: true) }
    let!(:card) { create(:payway_v2_saved_payment_source, :card, user: user, payment_method: payment_method) }

    before do
      create(:payway_v2_saved_payment_source, user: user, state: 'removed')
      create(:payway_v2_saved_payment_source)
    end

    it "lists the user's active items, default first, without the PayWay token" do
      get base_path

      data = JSON.parse(response.body)['data']
      expect(data.pluck('id')).to eq [account.id.to_s, card.id.to_s]
      expect(data.first['attributes']).to include('kind' => 'account', 'masked_number' => '*****1481', 'default' => true, 'expired' => false, 'renewable' => true)
      expect(response.body).not_to include(account.pwt)
      expect(response.body).not_to include('ctid')
    end

    it 'includes the payment method it was linked through, so changing its icon in admin updates the item' do
      payment_method.update!(preferred_icon_name: 'payway_abapay_khqr', preferred_api_key: 'SECRET-KEY')

      get base_path

      json = JSON.parse(response.body)
      expect(json['data'].map { |item| item.dig('relationships', 'payment_method', 'data', 'id') }).to all(eq(payment_method.id.to_s))
      expect(json['included'].map { |item| [item['id'], item['attributes']['icon_name']] }).to eq [[payment_method.id.to_s, 'payway_abapay_khqr']]
      expect(response.body).not_to include('SECRET-KEY')
    end

    it 'loads the payment methods in one query however many items there are' do
      other_method = create(:payway_v2_gateway, stores: [store], preferred_credentials_on_file_kind: 'card')
      create(:payway_v2_saved_payment_source, :card, user: user, payment_method: other_method)
      queries = []
      counter = ->(*, payload) { queries << payload[:sql] if payload[:sql].match?(/FROM "spree_payment_methods" WHERE.*"id" (IN|=)/) }

      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { get base_path }

      expect(JSON.parse(response.body)['included'].size).to eq 2
      expect(queries.size).to eq 1
    end

    it "offers a link option per kind the store has a method for, with that method's name and icon" do
      payment_method.update!(name: 'ABA (saved)', preferred_icon_name: 'payway_abapay_khqr')
      create(:payway_v2_gateway, stores: [store], preferred_credentials_on_file_kind: 'account')
      create(:payway_v2_gateway, stores: [store])

      get base_path

      expect(JSON.parse(response.body)['meta']['link_options']).to eq [
        { 'kind' => 'account', 'name' => 'ABA (saved)', 'icon_name' => 'payway_abapay_khqr', 'payment_method_id' => payment_method.id }
      ]
    end

    it 'still lists an item frozen in ABA Mobile, so the user can remove it' do
      frozen = create(:payway_v2_saved_payment_source, :card, user: user, payment_method: payment_method, state: 'frozen')

      get base_path

      expect(JSON.parse(response.body)['data'].pluck('id')).to include(frozen.id.to_s)
    end

    it "lists only the items the order's payment methods can charge, without link options" do
      order = create(:order, user: user, store: store, currency: 'USD')
      account.update!(expires_at: 1.day.ago)
      create(:payway_gateway, stores: [store])

      get base_path, params: { order_token: order.token }

      json = JSON.parse(response.body)
      expect(json['data'].pluck('id')).to eq [card.id.to_s]
      expect(json['included'].pluck('id')).to eq [payment_method.id.to_s]
      expect(json['meta']).to be_blank
    end
  end

  describe 'POST #create' do
    it "starts linking through the store's method for that kind and returns its link page" do
      start = Spree::ServiceModule::Result.new(true, { kind: 'account', link_token: 'LT', link_url: 'https://pay.example/vpago_payment_sources/link?token=LT' }, nil)
      service = instance_double(Vpago::PaymentSources::PaywayV2::StartLink)
      allow(Vpago::PaymentSources::PaywayV2::StartLink).to receive(:new).and_return(service)
      expect(service).to receive(:call).with(payment_method: payment_method, user: user, platform: 'web').and_return(start)

      post base_path, params: { kind: 'account', platform: 'web' }

      expect(response).to have_http_status(:created)
      expect(JSON.parse(response.body)).to include('link_token' => 'LT', 'link_url' => 'https://pay.example/vpago_payment_sources/link?token=LT')
    end

    it "refuses a kind the store's active methods don't offer" do
      create(:payway_v2_gateway, stores: [store], preferred_credentials_on_file_kind: 'card', active: false)
      create(:payway_v2_gateway, stores: [create(:store)], preferred_credentials_on_file_kind: 'card')

      post base_path, params: { kind: 'card' }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(JSON.parse(response.body)['error']).to eq 'payment_method_not_found'
    end
  end

  describe 'POST #confirm' do
    let(:attempt) { { user_id: user.id, payment_method_id: payment_method.id, kind: 'account', request_id: 'R123456789' } }
    let(:ctid) { Vpago::PaymentSources::PaywayV2::FindOrCreateCtid.call(user: user).value[:ctid] }

    it 'returns the item once ABA issued the token' do
      stub_credentials_client(Vpago::PaywayV2::Credentials::TokenDetails, response_body: token_details_body(pwt: 'PWT0001', ctid: ctid))

      post "#{base_path}/confirm", params: { link_token: Vpago::PaymentSources::LinkToken.generate(**attempt) }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body).dig('data', 'attributes', 'kind')).to eq 'account'
    end

    it 'answers 202 while the customer has not approved yet' do
      stub_credentials_client(Vpago::PaywayV2::Credentials::TokenDetails, response_body: { status: { code: '00' }, data: {} })

      post "#{base_path}/confirm", params: { link_token: Vpago::PaymentSources::LinkToken.generate(**attempt) }

      expect(response).to have_http_status(:accepted)
    end

    it 'refuses a link whose payment method was turned off meanwhile' do
      payment_method.update!(active: false)

      post "#{base_path}/confirm", params: { link_token: Vpago::PaymentSources::LinkToken.generate(**attempt) }

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "refuses another user's link token" do
      post "#{base_path}/confirm", params: { link_token: Vpago::PaymentSources::LinkToken.generate(**attempt, user_id: user.id + 1) }

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe 'PATCH #update' do
    it 'makes the item the default' do
      old_default = create(:payway_v2_saved_payment_source, user: user, is_default: true)
      source = create(:payway_v2_saved_payment_source, user: user)

      patch "#{base_path}/#{source.id}", params: { default: true }

      expect(response).to have_http_status(:ok)
      expect(source.reload.is_default).to be true
      expect(old_default.reload.is_default).to be false
    end
  end

  describe 'DELETE #destroy' do
    it 'removes the item' do
      source = create(:payway_v2_saved_payment_source, user: user)
      stub_credentials_client(Vpago::PaywayV2::Credentials::Remove)

      delete "#{base_path}/#{source.id}"

      expect(response).to have_http_status(:no_content)
      expect(source.reload).to be_removed
    end

    it "can't remove someone else's item" do
      source = create(:payway_v2_saved_payment_source)

      delete "#{base_path}/#{source.id}"

      expect(response).to have_http_status(:not_found)
      expect(source.reload).to be_active
    end
  end

  describe 'POST #renew' do
    it 'starts renewing the account from the platform the app runs on' do
      source = create(:payway_v2_saved_payment_source, user: user)

      post "#{base_path}/#{source.id}/renew", params: { platform: 'ios' }

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body['link_url']).to include('/vpago_payment_sources/link?')
      expect(Vpago::PaymentSources::LinkToken.decode(body['link_token'])).to include(payment_source_id: source.id, platform: 'ios')
    end

    it "answers 422, not 500, for an item its gateway can't renew" do
      source = Spree::PaymentSource.create!(user: user, payment_method: create(:payway_gateway), gateway_payment_profile_id: SecureRandom.hex(8))

      post "#{base_path}/#{source.id}/renew"

      expect(response).to have_http_status(:unprocessable_entity)
      expect(JSON.parse(response.body)['error']).to eq 'not_renewable'
    end
  end
end
