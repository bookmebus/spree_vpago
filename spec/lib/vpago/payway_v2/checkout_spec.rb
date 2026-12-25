require 'spec_helper'

RSpec.describe Vpago::PaywayV2::Checkout do
  describe "#gateway_params" do
    let(:payment) { create(:payway_payment) }

    context 'view_type' do
      subject { described_class.new(payment) }

      before do
        allow(subject).to receive(:hash_hmac).and_return "fake_hash_hmac"
      end

      it 'add view_type to gateway_params if view_type is not nil' do
        allow(subject).to receive(:view_type).and_return "qr"

        expect(subject.gateway_params[:view_type]).to eq "qr"
        expect(subject.gateway_params).to have_key(:view_type)
      end

      it 'not add view_type to gateway_params if view_type is nil' do
        allow(subject).to receive(:view_type).and_return nil

        expect(subject.gateway_params).not_to have_key(:view_type)
      end
    end

    context 'currency' do
      let(:order) { create(:order, currency: 'KHR') }
      let(:payment) { create(:payway_payment, order: order, amount: 4000) }

      subject { described_class.new(payment) }

      before do
        allow(subject).to receive(:hash_hmac).and_return "fake_hash_hmac"
      end

      it 'includes currency and formats KHR amount without decimals' do
        expect(subject.gateway_params[:currency]).to eq 'KHR'
        expect(subject.gateway_params[:amount]).to eq '4000'
      end

      it 'omits currency if blank' do
        allow(subject).to receive(:currency).and_return nil

        expect(subject.gateway_params).not_to have_key(:currency)
      end

      it 'raises when KHR amount is below ABA minimum of 100 KHR' do
        small_payment = create(:payway_payment, order: order, amount: 50)

        expect { described_class.new(small_payment).gateway_params }.to raise_error(ArgumentError, /at least 100 KHR/)
      end
    end

    context 'skip_success_page' do
      subject { described_class.new(payment) }

      before do
        allow(subject).to receive(:hash_hmac).and_return "fake_hash_hmac"
      end

      it 'always includes skip_success_page with value 1' do
        expect(subject.gateway_params[:skip_success_page]).to eq 1
        expect(subject.gateway_params).to have_key(:skip_success_page)
      end
    end
  end
end
