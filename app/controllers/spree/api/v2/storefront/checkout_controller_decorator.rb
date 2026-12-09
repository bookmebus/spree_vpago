module Spree
  module Api
    module V2
      module Storefront
        module CheckoutControllerDecorator
          # override
          def create_payment_service
            Vpago::Payments::FindOrCreate
          end
        end
      end
    end
  end
end

Spree::Api::V2::Storefront::CheckoutController.prepend(Spree::Api::V2::Storefront::CheckoutControllerDecorator)
