module Vpago
  module PaymentSources
    module PaywayV2
      # Starts extending an account token. Like StartLink it only returns the link page, which asks
      # PayWay to renew (see BuildLinkPage); Activate, with the payment_source_id in the link token,
      # then saves the new expiry.
      class StartRenew
        prepend Spree::ServiceModule::Base

        def call(payment_source:, platform: nil)
          return failure(nil, :not_renewable) unless payment_source.renewable?

          link_token = LinkToken.generate(
            user_id: payment_source.user_id,
            payment_method_id: payment_source.payment_method_id,
            kind: payment_source.kind,
            request_id: LinkToken.new_request_id,
            payment_source_id: payment_source.id,
            previous_expires_at: payment_source.expires_at&.to_i,
            platform: platform.presence
          )

          success(kind: payment_source.kind, link_token: link_token, link_url: Urls.link_url(link_token))
        end
      end
    end
  end
end
