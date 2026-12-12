module Vpago
  module PaymentSources
    # Removes every saved item of a user still linked at ABA, frozen ones included, for account
    # deletion: a frozen token can be unfrozen and charge again. Each item that ABA
    # answered for is marked removed, so a retry only repeats the ones that hit a network error.
    class RemoveAllForUser
      prepend Spree::ServiceModule::Base

      def call(user_id:)
        failed_ids = Spree::PaymentSources::PaywayV2.linked.where(user_id: user_id).filter_map do |payment_source|
          payment_source.id unless Remove.call(payment_source: payment_source).success?
        end

        return failure(nil, "Could not remove payment sources #{failed_ids.join(', ')}") if failed_ids.any?

        success(user_id: user_id)
      end
    end
  end
end
