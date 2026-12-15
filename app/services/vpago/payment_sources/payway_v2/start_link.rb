module Vpago
  module PaymentSources
    module PaywayV2
      # Starts linking an ABA account or a card. Nothing is asked of PayWay yet: the link page does
      # that once the customer opens it (see BuildLinkPage), so the app only ever gets a link_url.
      # The user's ctid is created here, on the app's POST, so the link page (a GET) only reads it.
      class StartLink
        prepend Spree::ServiceModule::Base

        def call(payment_method:, user:, platform: nil)
          FindOrCreateCtid.call(user: user)
          kind = payment_method.payment_source_link_kind
          link_token = LinkToken.generate(
            user_id: user.id,
            payment_method_id: payment_method.id,
            kind: kind,
            request_id: LinkToken.new_request_id,
            platform: platform.presence
          )

          success(kind: kind, link_token: link_token, link_url: Urls.link_url(link_token))
        end
      end
    end
  end
end
