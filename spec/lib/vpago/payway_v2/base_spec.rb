require 'spec_helper'

RSpec.describe Vpago::PaywayV2::Base do
  let!(:default_payout_profile) { create(:payway_payout_profile, active: true, bank_account_number: '333', default: true, verified_at: DateTime.current)}

  describe "#first_name" do
    it "return its first_name if there is no space surrounding it" do
      bill_address = create(:bill_address, first_name: 'Joe', last_name: 'Ann')
      order = create(:order, billing_address: bill_address)
      payment = create(:payment, order: order)

      subject = described_class.new(payment, {})
      expect(subject.first_name).to eq 'Joe'

    end

    it 'trim the space if there are spaces surrounding the first_name' do
      bill_address = create(:bill_address, first_name: ' Joe with ', last_name: 'Ann')
      order = create(:order, billing_address: bill_address)
      payment = create(:payment, order: order)

      subject = described_class.new(payment, {})
      expect(subject.first_name).to eq 'Joe with'
    end
  end

  describe "#last_name" do
    it "return its last_name if there is no spaces surrounding the last_name" do
      bill_address = create(:bill_address, first_name: 'Joe', last_name: 'Ann')
      order = create(:order, billing_address: bill_address)
      payment = create(:payment, order: order)

      subject = described_class.new(payment, {})
      expect(subject.last_name).to eq 'Ann'

    end

    it 'trim the space if there are spaces surrounding the last_name' do
      bill_address = create(:bill_address, first_name: ' Joe with ', last_name: ' Awesome Ann ')
      order = create(:order, billing_address: bill_address)
      payment = create(:payment, order: order)

      subject = described_class.new(payment, {})
      expect(subject.last_name).to eq 'Awesome Ann'
    end
  end

  describe "#continue_success_url" do
    it "return payment processing url" do
      payment = create(:payway_payment)
      subject = described_class.new(payment)

      expect(subject.continue_success_url).to eq payment.processing_url
    end
  end

  describe "#return_deeplink_url" do
    subject { described_class.new(payment) }

    context 'when app_scheme is present' do
      let(:method) { create(:payway_v2_gateway, preferred_app_scheme: 'bookmeplus') }
      let(:payment) { create(:payway_v2_payment, payment_method: method) }

      subject { described_class.new(payment) }

      it 'return continue_success_url but with app_scheme' do
        continue_success_uri = URI.parse(subject.continue_success_url)
        return_deeplink_uri = URI.parse(subject.return_deeplink_url)

        expect(continue_success_uri.scheme).to eq 'http'
        expect(return_deeplink_uri.scheme).to eq 'bookmeplus'
        expect(return_deeplink_uri.host).to eq continue_success_uri.host
        expect(return_deeplink_uri.path).to eq continue_success_uri.path
        expect(return_deeplink_uri.query).to eq continue_success_uri.query
      end
    end

    context 'when app_scheme is not present' do
      let(:method) { create(:payway_v2_gateway) }
      let(:payment) { create(:payway_v2_payment, payment_method: method) }

      it "return continue_success_url directly" do
        expect(subject.return_deeplink_url).to eq subject.continue_success_url
      end
    end
  end

  describe "#return_deeplink" do
    context 'when return_deeplink_url is not present?' do
      let(:payment) { create(:payway_v2_payment) }

      subject { described_class.new(payment) }

      it 'return nil' do
        allow(subject).to receive(:return_deeplink_url).and_return nil

        expect(subject.return_deeplink_url).to eq nil
        expect(subject.return_deeplink).to eq nil
      end
    end

    context 'when return_deeplink_url is present?' do
      let(:payment) { create(:payway_v2_payment) }

      subject { described_class.new(payment) }

      it 'return encoded base 64 of android / ios deeplink' do
        allow(subject).to receive(:return_deeplink_url).and_return 'bookmeplus://contigo.asia/webhook/payways/v2_continue?app_checkout=no&order_channel=spree&order_number=R226226575&tran_id=PF2IM21Q'

        expect(subject.return_deeplink).to eq Base64.strict_encode64({ android_scheme: subject.return_deeplink_url, ios_scheme: subject.return_deeplink_url }.to_json)
        expect(subject.return_deeplink).to eq "eyJhbmRyb2lkX3NjaGVtZSI6ImJvb2ttZXBsdXM6Ly9jb250aWdvLmFzaWEvd2ViaG9vay9wYXl3YXlzL3YyX2NvbnRpbnVlP2FwcF9jaGVja291dD1ub1x1MDAyNm9yZGVyX2NoYW5uZWw9c3ByZWVcdTAwMjZvcmRlcl9udW1iZXI9UjIyNjIyNjU3NVx1MDAyNnRyYW5faWQ9UEYySU0yMVEiLCJpb3Nfc2NoZW1lIjoiYm9va21lcGx1czovL2NvbnRpZ28uYXNpYS93ZWJob29rL3BheXdheXMvdjJfY29udGludWU/YXBwX2NoZWNrb3V0PW5vXHUwMDI2b3JkZXJfY2hhbm5lbD1zcHJlZVx1MDAyNm9yZGVyX251bWJlcj1SMjI2MjI2NTc1XHUwMDI2dHJhbl9pZD1QRjJJTTIxUSJ9"
      end
    end
  end

  describe "#view_type" do
    it "return view_type: hosted_view" do
      payment = create(:payway_payment)
      subject = described_class.new(payment)

      expect(subject.view_type).to eq 'hosted_view'
    end
  end

  describe '#payout' do
    let(:payment) { create(:payway_payment) }
    subject { described_class.new(payment) }

    context 'when there are payouts' do
      let(:payouts) { [{ acc: '123456789', amt: '100.00' }] }

      it 'returns encoded payouts JSON' do
        allow_any_instance_of(Vpago::PaywayV2::PayoutsParamsConstructor).to receive(:call).and_return(payouts)

        encoded_payouts = Base64.strict_encode64(payouts.to_json)

        expect(subject.payout).to eq(encoded_payouts)
      end
    end

    context 'when there are no payouts' do
      let(:empty_payouts) { [] }

      it 'returns nil' do
        allow_any_instance_of(Vpago::PaywayV2::PayoutsParamsConstructor).to receive(:call).and_return(empty_payouts)

        expect(subject.payout).to be_nil
      end
    end
  end

  describe '#currency' do
    it 'returns the uppercased payment currency' do
      order = create(:order, currency: 'KHR')
      payment = create(:payway_payment, order: order)

      expect(described_class.new(payment).currency).to eq 'KHR'
    end
  end

  describe '#amount' do
    it 'formats USD amounts with two decimal places' do
      order = create(:order, currency: 'USD')
      payment = create(:payway_payment, order: order, amount: 29.9)

      expect(described_class.new(payment).amount).to eq '29.90'
    end

    it 'formats KHR amounts as whole numbers without decimals' do
      order = create(:order, currency: 'KHR')
      payment = create(:payway_payment, order: order, amount: 4000.0)

      expect(described_class.new(payment).amount).to eq '4000'
    end

    it 'does not add USD transaction_fee_fix onto KHR amounts' do
      payment_method = create(:payway_v2_gateway, preferred_transaction_fee_fix: '1.50', preferred_transaction_fee_percentage: '0')
      order = create(:order, currency: 'KHR')
      payment = create(:payway_v2_payment, order: order, payment_method: payment_method, amount: 4000.0)

      base = described_class.new(payment)
      expect(base.transaction_fee_fix).to eq 0.0
      expect(base.amount).to eq '4000'
    end

    it 'still applies transaction_fee_percentage to KHR amounts' do
      payment_method = create(:payway_v2_gateway, preferred_transaction_fee_fix: '1.50', preferred_transaction_fee_percentage: '2.5')
      order = create(:order, currency: 'KHR')
      payment = create(:payway_v2_payment, order: order, payment_method: payment_method, amount: 4000.0)

      expect(described_class.new(payment).amount).to eq '4100'
    end

    it 'enforces ABA minimum of 100 KHR' do
      order = create(:order, currency: 'KHR')
      payment = create(:payway_payment, order: order, amount: 50.0)

      expect { described_class.new(payment).amount }.to raise_error(ArgumentError, /at least 100 KHR/)
    end

    it 'accepts exactly 100 KHR' do
      order = create(:order, currency: 'KHR')
      payment = create(:payway_payment, order: order, amount: 100.0)

      expect(described_class.new(payment).amount).to eq '100'
    end
  end

  describe '#hash_data' do
    let(:payment_method) { create(:payway_v2_gateway) }
    let(:payment) { create(:payway_payment, payment_method: payment_method) }

    subject { described_class.new(payment) }

    let(:req_time) { '20240516113705' }
    let(:merchant_id) { 'contingo' }
    let(:transaction_id) { 'PFSG7VBE' }
    let(:amount) { '29.99' }
    let(:type) { 'purchase' }
    let(:first_name) { 'John' }
    let(:last_name) { 'Doe' }
    let(:email) { 'john@example.com' }
    let(:phone) { '123456789' }
    let(:payment_option) { 'abapay' }
    let(:return_url) { 'https://contigo.asia/webhook/payways/return' }
    let(:continue_success_url) { 'https://contigo.asia/webhook/payways/v2_continue?app_checkout=no&order_number=R127975733&tran_id=PFSG7VBE' }
    let(:return_deeplink) { 'eyJhbmRyb2lkX3NjaGVtZSI6ImJvb2ttZXBsdXM6Ly9jb250aWdvLmFzaWEvd2ViaG9vay9wYXl3YXlzL3YyX2NvbnRpbnVlP2FwcF9jaGVja291dD1ub1x1MDAyNm9yZGVyX2NoYW5uZWw9c3ByZWVcdTAwMjZvcmRlcl9udW1iZXI9UjIyNjIyNjU3NVx1MDAyNnRyYW5faWQ9UEYySU0yMVEiLCJpb3Nfc2NoZW1lIjoiYm9va21lcGx1czovL2NvbnRpZ28uYXNpYS93ZWJob29rL3BheXdheXMvdjJfY29udGludWU/YXBwX2NoZWNrb3V0PW5vXHUwMDI2b3JkZXJfY2hhbm5lbD1zcHJlZVx1MDAyNm9yZGVyX251bWJlcj1SMjI2MjI2NTc1XHUwMDI2dHJhbl9pZD1QRjJJTTIxUSJ9' }
    let(:currency) { 'USD' }
    let(:return_params) { "{\"tran_id\":\"PFSG7VBE\"}" }

    before do
      allow(subject).to receive(:req_time).and_return(req_time)
      allow(subject).to receive(:merchant_id).and_return(merchant_id)
      allow(subject).to receive(:transaction_id).and_return(transaction_id)
      allow(subject).to receive(:amount).and_return(amount)
      allow(subject).to receive(:type).and_return(type)
      allow(subject).to receive(:first_name).and_return(first_name)
      allow(subject).to receive(:last_name).and_return(last_name)
      allow(subject).to receive(:email).and_return(email)
      allow(subject).to receive(:phone).and_return(phone)
      allow(subject).to receive(:payment_option).and_return(payment_option)
      allow(subject).to receive(:return_url).and_return(return_url)
      allow(subject).to receive(:continue_success_url).and_return(continue_success_url)
      allow(subject).to receive(:return_deeplink).and_return(return_deeplink)
      allow(subject).to receive(:currency).and_return(currency)
      allow(subject).to receive(:return_params).and_return(return_params)
    end

    context 'when payout is nil' do
      it 'constuct without payout' do
        allow(subject).to receive(:payout).and_return(nil)

        expect(subject.hash_data).to eq([
          req_time,
          merchant_id,
          transaction_id,
          amount,
          first_name,
          last_name,
          email,
          phone,
          type,
          payment_option,
          return_url,
          continue_success_url,
          return_deeplink,
          currency,
          return_params,
          '1'
        ].join(""))
      end
    end

    context 'when payout is present?' do
      it 'constuct with payout' do
        payout = 'W3siYWNjIjoiMTIzNDU2Nzg5IiwiYW10IjoiMTAwLjAwIn1d'

        allow(subject).to receive(:payout).and_return(payout)

        expect(subject.hash_data).to eq([
          req_time,
          merchant_id,
          transaction_id,
          amount,
          first_name,
          last_name,
          email,
          phone,
          type,
          payment_option,
          return_url,
          continue_success_url,
          return_deeplink,
          currency,
          return_params,
          payout,
          '1'
        ].join(""))
      end
    end

    context 'when currency is KHR' do
      let(:currency) { 'KHR' }
      let(:amount) { '4000' }

      it 'places KHR between return_deeplink and return_params' do
        allow(subject).to receive(:payout).and_return(nil)

        expect(subject.hash_data).to include("#{return_deeplink}KHR#{return_params}")
      end
    end
  end

  describe '#skip_success_page' do
    let(:payment) { create(:payway_payment) }
    subject { described_class.new(payment) }

    it 'returns 1 by default' do
      expect(subject.skip_success_page).to eq 1
    end
  end

  describe '#hash_data with skip_success_page' do
    let(:payment_method) { create(:payway_v2_gateway) }
    let(:payment) { create(:payway_payment, payment_method: payment_method) }
    subject { described_class.new(payment) }

    before do
      allow(subject).to receive(:req_time).and_return('20240516113705')
      allow(subject).to receive(:merchant_id).and_return('contingo')
      allow(subject).to receive(:transaction_id).and_return('PFSG7VBE')
      allow(subject).to receive(:amount).and_return('29.99')
      allow(subject).to receive(:type).and_return('purchase')
      allow(subject).to receive(:first_name).and_return('John')
      allow(subject).to receive(:last_name).and_return('Doe')
      allow(subject).to receive(:email).and_return('john@example.com')
      allow(subject).to receive(:phone).and_return('123456789')
      allow(subject).to receive(:payment_option).and_return('abapay')
      allow(subject).to receive(:return_url).and_return('https://contigo.asia/webhook/payways/return')
      allow(subject).to receive(:continue_success_url).and_return('https://contigo.asia/webhook/payways/v2_continue?app_checkout=no&order_number=R127975733&tran_id=PFSG7VBE')
      allow(subject).to receive(:return_deeplink).and_return('deeplink')
      allow(subject).to receive(:return_params).and_return('{"tran_id":"PFSG7VBE"}')
      allow(subject).to receive(:payout).and_return(nil)
      allow(subject).to receive(:skip_success_page).and_return(1)
    end

    it 'includes skip_success_page in hash_data' do
      expect(subject.hash_data).to end_with('1')
    end
  end
end
