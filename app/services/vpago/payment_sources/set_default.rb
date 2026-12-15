module Vpago
  module PaymentSources
    # Works for any gateway's item: the default is one per customer across all of them.
    class SetDefault
      prepend Spree::ServiceModule::Base

      def call(payment_source:)
        return failure(nil, :not_active) unless payment_source.active?

        # Vpago::PaymentSourceDecorator's after_save clears the user's other default.
        payment_source.update!(default: true)
        success(payment_source: payment_source)
      end
    end
  end
end
