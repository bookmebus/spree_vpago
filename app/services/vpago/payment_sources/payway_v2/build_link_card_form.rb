module Vpago
  module PaymentSources
    module PaywayV2
      # Builds the signed PayWay link-card request that the link_card page posts from the customer's
      # browser: link-card answers with ABA's own card form, not JSON, so our server can't call it.
      class BuildLinkCardForm
        prepend Spree::ServiceModule::Base

        def call(link_token:)
          attempt = LinkToken.decode(link_token)
          return failure(nil, :link_token_expired) unless attempt && attempt[:kind] == 'card'

          payment_method = Spree::PaymentMethod.find_by(id: attempt[:payment_method_id])
          user = Spree.user_class.find_by(id: attempt[:user_id])
          return failure(nil, :link_token_expired) unless payment_method&.active? && user

          link_card = Vpago::PaywayV2::Credentials::LinkCard.new(
            payment_method,
            ctid: FindOrCreateCtid.call(user: user).value[:ctid],
            request_id: attempt[:request_id],
            callback_url: Urls.callback_url(link_token),
            continue_success_url: Urls.link_card_done_url
          )

          VpagoLogger.log(label: 'Vpago::PaymentSources::PaywayV2::BuildLinkCardForm', data: { user_id: user.id, payment_method_id: payment_method.id, request_id: attempt[:request_id] })
          success(link_card: link_card)
        end
      end
    end
  end
end
