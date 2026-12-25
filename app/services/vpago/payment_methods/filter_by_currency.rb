module Vpago
  module PaymentMethods
    # Keeps only the payment methods that can settle in the requested currency
    # (see PaymentMethodCurrencies). A query param rather than a header when exposed
    # on catalog endpoints so CDN caches vary cleanly by URL.
    class FilterByCurrency
      attr_reader :payment_methods, :currency

      def initialize(payment_methods:, currency:)
        @payment_methods = payment_methods
        @currency = currency.to_s.strip.upcase.presence
      end

      def execute
        return payment_methods if currency.blank?

        payment_methods.select { |payment_method| payment_method.supports_currency?(currency) }
      end
    end
  end
end
