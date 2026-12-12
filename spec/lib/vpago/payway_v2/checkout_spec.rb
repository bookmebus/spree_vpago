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

    context 'firstname and lastname' do
      subject { described_class.new(payment) }

      before do
        allow(subject).to receive(:hash_hmac).and_return "fake_hash_hmac"
      end

      it 'adds them when present' do
        allow(subject).to receive(:first_name).and_return 'Joe'
        allow(subject).to receive(:last_name).and_return 'Ann'

        expect(subject.gateway_params).to include(firstname: 'Joe', lastname: 'Ann')
      end

      it 'leaves them out when nil' do
        allow(subject).to receive(:first_name).and_return nil
        allow(subject).to receive(:last_name).and_return nil

        expect(subject.gateway_params).not_to have_key(:firstname)
        expect(subject.gateway_params).not_to have_key(:lastname)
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
