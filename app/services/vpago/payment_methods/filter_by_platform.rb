module Vpago
  module PaymentMethods
    # Keeps the payment methods the requesting client can use, from its `platform` query param
    # (see PaymentMethodPlatforms). A param rather than a header, because the payment methods
    # catalog is CDN-cached by URL and a header would let one platform's list reach the others.
    class FilterByPlatform
      attr_reader :payment_methods, :platform

      def initialize(payment_methods:, platform:)
        @payment_methods = payment_methods
        @platform = Spree::PaymentMethod.normalize_platform(platform)
      end

      def execute
        payment_methods.select { |payment_method| payment_method.available_on_platform?(platform) }
      end
    end
  end
end
