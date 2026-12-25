module Vpago
  module Admin
    module BaseHelperDecorator
      def acleda_payment_card_options
        { '0 - XPAY': 0, '1 - Visa, Master Card, etc.': 1 }
      end

      # frontend should implement these in UI
      def available_payment_icons
        %w[
          payway_abapay_khqr
          payway_abapay
          payway_alipay
          payway_wechat
          acleda_v2
          acleda_v2_khqr
          acleda_v2_cards
          acleda
          acleda_khqr
          acleda_cards
          cheque
          payway_cards
          payway_google_pay
          wingpay
          vattanac_mini_app
          vattanac
          true_money
        ]
      end

      def available_vattanac_payment_options
        %w[khqr deeplink all]
      end

      def available_acleda_v2_modes
        Spree::Gateway::AcledaV2::MODES
      end

      def available_supported_currencies(payment_method = nil)
        store_currencies = if respond_to?(:current_store) && current_store.respond_to?(:supported_currencies_list)
                             current_store.supported_currencies_list.map(&:iso_code)
                           else
                             []
                           end
        configured = payment_method.respond_to?(:supported_currencies) ? payment_method.supported_currencies : []
        (%w[USD KHR] + store_currencies + configured).map { |code| code.to_s.strip.upcase }.compact_blank.uniq
      end

      def supported_currencies_checkboxes(form)
        object = form.object
        selected = object.respond_to?(:supported_currencies) ? object.supported_currencies : []
        field_name = "#{form.object_name}[supported_currencies][]"
        hidden = hidden_field_tag(field_name, '', id: nil)

        checkboxes = available_supported_currencies(object).map do |code|
          input_id = "#{form.object_name}_supported_currencies_#{code.downcase}"
          content_tag(:div, class: 'form-check form-check-inline my-1') do
            check_box_tag(field_name, code, selected.include?(code), id: input_id, class: 'form-check-input') +
              label_tag(input_id, code, class: 'form-check-label')
          end
        end

        content_tag(:div, safe_join([hidden] + checkboxes), class: 'mt-1', data: { hook: 'supported_currencies' })
      end

      def preference_field_for(form, field, options)
        case field
        when 'preferred_acleda_type'
          return form.select(:preferred_acleda_type, form.object.class::TYPES, {}, class: 'fullwidth select2')
        when 'preferred_acleda_payment_card'
          return form.select(:preferred_acleda_payment_card, acleda_payment_card_options, {},
                             class: 'fullwidth select2')
        when 'preferred_icon_name'
          return form.select(:preferred_icon_name, available_payment_icons, {}, class: 'fullwidth select2')
        when 'preferred_payment_option'
          return form.select(:preferred_payment_option, Spree::Gateway::PaywayV2::PAYMENT_OPTIONS, {}, class: 'fullwidth select2')
        when 'preferred_abapay_khqr_deeplink_option'
          return ''.html_safe unless form.object.abapay_khqr_deeplink?

          return form.select(:preferred_abapay_khqr_deeplink_option, Spree::Gateway::PaywayV2::ABAPAY_KHQR_DEEPLINK_OPTIONS, {}, class: 'fullwidth select2')
        when 'preferred_vattanac_payment_option'
          return form.select(:preferred_vattanac_payment_option, available_vattanac_payment_options, {}, class: 'fullwidth select2')
        when 'preferred_acleda_v2_mode'
          return form.select(:preferred_acleda_v2_mode, available_acleda_v2_modes, {}, class: 'fullwidth select2')
        when 'preferred_platform_bits'
          return form.select(:platforms, Spree::PaymentMethod::PLATFORM_BITS.keys, { include_hidden: true }, multiple: true, class: 'fullwidth select2')
        when 'preferred_supported_currencies'
          return supported_currencies_checkboxes(form)
        end
        super
      end
    end
  end
end

Spree::Admin::BaseHelper.prepend(Vpago::Admin::BaseHelperDecorator)
