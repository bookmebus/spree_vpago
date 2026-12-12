require 'spec_helper'

RSpec.describe Vpago::PaymentSources::StartLink do
  let(:user) { create(:user) }
  let(:store) { Spree::Store.default.persisted? ? Spree::Store.default : create(:store) }
  let!(:account_method) { create(:payway_v2_gateway, stores: [store], preferred_credentials_on_file_kind: 'account', preferred_app_scheme: 'bookmeplus') }
  let!(:card_method) { create(:payway_v2_gateway, stores: [store], preferred_credentials_on_file_kind: 'card') }

  context 'with an account' do
    let(:link_response) { { status: { code: '00' }, deeplink: 'abamobilebank://link', qr_string: 'QR', qr_image: 'data:image/png;base64,AA' } }

    it 'returns the ABA Mobile deeplink, the QR and a link token for this attempt' do
      posts = stub_credentials_client(Vpago::PaywayV2::Credentials::LinkAccount, response_body: link_response)

      result = described_class.call(user: user, kind: 'account', store: store, platform: 'android')

      expect(result).to be_success
      expect(result.value).to include(kind: 'account', deeplink: 'abamobilebank://link', qr_string: 'QR')
      attempt = Vpago::PaymentSources::LinkToken.decode(result.value[:link_token])
      expect(attempt).to include(user_id: user.id, payment_method_id: account_method.id, kind: 'account', request_id: posts.first[:body]['request_id'])
      expect(posts.first[:body]['return_deeplink']).to be_present
      expect(Base64.decode64(posts.first[:body]['callback_url'])).to include('/vpago_payment_sources/callback?token=')
    end

    it 'sends no return deeplink from the web build' do
      posts = stub_credentials_client(Vpago::PaywayV2::Credentials::LinkAccount, response_body: link_response)

      described_class.call(user: user, kind: 'account', store: store, platform: 'web')

      expect(posts.first[:body]['return_deeplink']).to be_blank
    end

    it 'fails with the PayWay message' do
      stub_credentials_client(Vpago::PaywayV2::Credentials::LinkAccount, response_body: { status: { code: '5', message: 'Invalid hash' } })

      result = described_class.call(user: user, kind: 'account', store: store)

      expect(result).to be_failure
      expect(result.error.to_s).to eq 'Invalid hash'
    end
  end

  it 'returns the link-card page for a card, without calling PayWay' do
    expect(Vpago::PaywayV2::Credentials::LinkCard).not_to receive(:new)

    result = described_class.call(user: user, kind: 'card', store: store)

    expect(result.value[:link_card_url]).to start_with('http://localhost:4000/vpago_payment_sources/link_card?token=')
    expect(Vpago::PaymentSources::LinkToken.decode(result.value[:link_token])).to include(kind: 'card', payment_method_id: card_method.id)
  end

  it 'rejects an unknown kind' do
    expect(described_class.call(user: user, kind: 'wallet', store: store).error.value).to eq :invalid_kind
  end

  it 'fails when the store has no payment method for that kind' do
    card_method.update!(preferred_credentials_on_file_kind: nil)

    expect(described_class.call(user: user, kind: 'card', store: store).error.value).to eq :payment_method_not_found
  end

  describe '.link_options' do
    it "offers one option per kind, with the method's name and icon" do
      account_method.update!(name: 'ABA (saved)', preferred_icon_name: 'payway_abapay_khqr')
      card_method.update!(name: 'Credit/Debit Card (saved)', preferred_icon_name: 'payway_cards')

      expect(described_class.link_options(store: store)).to eq [
        { kind: 'account', name: 'ABA (saved)', icon_name: 'payway_abapay_khqr', payment_method_id: account_method.id },
        { kind: 'card', name: 'Credit/Debit Card (saved)', icon_name: 'payway_cards', payment_method_id: card_method.id }
      ]
    end

    it 'leaves out a kind the store has no method for' do
      card_method.update!(preferred_credentials_on_file_kind: nil)

      expect(described_class.link_options(store: store).pluck(:kind)).to eq ['account']
    end
  end
end
