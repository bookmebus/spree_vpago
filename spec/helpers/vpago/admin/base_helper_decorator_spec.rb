require 'spec_helper'

RSpec.describe Vpago::Admin::BaseHelperDecorator, type: :helper do
  describe '#preference_field_for' do
    let(:payment_method) { build(:payway_v2_gateway, supported_currencies: %w[USD]) }
    let(:form) do
      ActionView::Helpers::FormBuilder.new(:gateway_payway_v2, payment_method, helper, {})
    end

    it 'renders USD and KHR checkboxes with a hidden blank input for preferred_supported_currencies' do
      html = helper.preference_field_for(form, 'preferred_supported_currencies', type: :array)

      expect(html).to include('type="hidden"')
      expect(html).to include('name="gateway_payway_v2[supported_currencies][]"')
      expect(html).to include('value="USD"')
      expect(html).to include('value="KHR"')
      expect(html).to match(/value="USD"[^>]*checked="checked"|checked="checked"[^>]*value="USD"/)
      expect(html).not_to match(/value="KHR"[^>]*checked="checked"|checked="checked"[^>]*value="KHR"/)
    end

    it 'checks KHR when enabled on the payment method' do
      payment_method.supported_currencies = %w[USD KHR]
      html = helper.preference_field_for(form, 'preferred_supported_currencies', type: :array)

      expect(html).to match(/value="KHR"[^>]*checked="checked"|checked="checked"[^>]*value="KHR"/)
    end
  end
end
