module Spree
  module V2
    module Storefront
      # A saved ABA account or card. Never exposes pwt or ctid: either one plus the merchant's
      # API key is enough to charge the item.
      class PaymentSourceSerializer < BaseSerializer
        set_type :payment_source

        attributes :kind, :masked_number, :card_type, :currency, :default, :expires_at, :payment_method_id

        attribute :expired, &:expired?
        attribute :renewable, &:renewable?

        # The logo of the payment method it was linked through, so changing that method's icon in
        # admin changes the saved items too (same preference as PaymentMethodSerializer#icon_name).
        attribute :icon_name do |payment_source|
          payment_source.payment_method&.preferences&.dig(:icon_name).presence
        end
      end
    end
  end
end
