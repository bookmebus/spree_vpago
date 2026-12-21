module Spree
  module V2
    module Storefront
      # A saved account or card, of any gateway. Never exposes the gateway's token or customer id
      # (PayWay's pwt and ctid): either one plus the merchant's API key is enough to charge the item.
      class PaymentSourceSerializer < BaseSerializer
        set_type :payment_source

        attributes :kind, :masked_number, :card_type, :currency, :expires_at

        attribute :default, &:is_default

        attribute :expired, &:expired?
        attribute :renewable, &:renewable?

        belongs_to :payment_method
      end
    end
  end
end
