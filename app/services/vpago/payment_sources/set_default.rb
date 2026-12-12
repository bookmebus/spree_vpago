module Vpago
  module PaymentSources
    class SetDefault
      prepend Spree::ServiceModule::Base

      def call(payment_source:)
        return failure(nil, :not_active) unless payment_source.active?

        # The model's after_save clears the user's other default.
        payment_source.update!(default: true)
        success(payment_source: payment_source)
      end
    end
  end
end
