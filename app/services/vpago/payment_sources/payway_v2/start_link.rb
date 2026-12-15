module Vpago
  module PaymentSources
    module PaywayV2
      # Starts linking an ABA account or a card through the payment method set up for that kind.
      # Nothing is stored until ABA issues the token (see Activate); the returned link_token is
      # what the callback and the app use to finish.
      #
      # account: PayWay is called now and answers with an ABA Mobile deeplink and a QR string
      #          (the web build shows the QR).
      # card:    the card form is posted by the customer's browser from link_card_url.
      class StartLink
        prepend Spree::ServiceModule::Base

        def call(payment_method:, user:, platform: nil)
          kind = payment_method.payment_source_link_kind
          ctid = FindOrCreateCtid.call(user: user).value[:ctid]
          request_id = LinkToken.new_request_id
          link_token = LinkToken.generate(user_id: user.id, payment_method_id: payment_method.id, kind: kind, request_id: request_id)

          if kind == 'card'
            success(kind: kind, link_token: link_token, link_card_url: Urls.link_card_url(link_token))
          else
            link_account(payment_method, ctid: ctid, request_id: request_id, link_token: link_token, platform: platform)
          end
        end

        private

        def link_account(payment_method, ctid:, request_id:, link_token:, platform:)
          client = Vpago::PaywayV2::Credentials::LinkAccount.new(
            payment_method,
            ctid: ctid,
            request_id: request_id,
            callback_url: Urls.callback_url(link_token),
            # The web build polls `confirm` instead of coming back from ABA Mobile.
            return_deeplink_url: platform.to_s == 'web' ? nil : Urls.app_return_url(payment_method, link_token)
          ).call

          log(request_id, client)
          return failure(nil, client.error_message.presence || :link_request_failed) unless client.success?

          success(kind: 'account', link_token: link_token, deeplink: client.deeplink, qr_string: client.qr_string)
        rescue Faraday::Error => e
          VpagoLogger.error(label: 'Vpago::PaymentSources::PaywayV2::StartLink failed', data: { request_id: request_id, error_class: e.class.name, error_message: e.message })
          failure(nil, :connection_failed)
        end

        def log(request_id, client)
          VpagoLogger.log(
            label: 'Vpago::PaymentSources::PaywayV2::StartLink',
            data: { request_id: request_id, payment_method_id: client.payment_method.id, success: client.success?, response: client.json_response.except('deeplink', 'qr_string') }
          )
        end
      end
    end
  end
end
