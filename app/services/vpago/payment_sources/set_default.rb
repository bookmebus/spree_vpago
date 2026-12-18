module Vpago
  module PaymentSources
    # Works for any gateway's item: the default is one per customer across all of them.
    class SetDefault
      prepend Spree::ServiceModule::Base

      def call(payment_source:)
        # The same rule the decorator hands the default on by: an expired item can't pay.
        return failure(nil, :not_usable) unless payment_source.usable?

        # Vpago::PaymentSourceDecorator's after_save clears the user's other default.
        payment_source.update!(is_default: true)
        success(payment_source: payment_source)
      end
    end
  end
end
