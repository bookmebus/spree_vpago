module Vpago
  module PaymentSources
    # Starts linking an ABA account or a card. Nothing is stored until ABA issues the token
    # (see Activate); the returned link_token is what the callback and the app use to finish.
    #
    # account: PayWay is called now and answers with an ABA Mobile deeplink and a QR string
    #          (the web build shows the QR).
    # card:    the card form is posted by the customer's browser from link_card_url.
    class StartLink
      prepend Spree::ServiceModule::Base

      def call(user:, kind:, store:, platform: nil)
        return failure(nil, :invalid_kind) unless Spree::PaymentSources::PaywayV2::KINDS.include?(kind.to_s)

        payment_method = self.class.payment_method_for(store: store, kind: kind.to_s)
        return failure(nil, :payment_method_not_found) if payment_method.nil?

        ctid = FindOrCreateCtid.call(user: user).value[:ctid]
        request_id = LinkToken.new_request_id
        link_token = LinkToken.generate(user_id: user.id, payment_method_id: payment_method.id, kind: kind.to_s, request_id: request_id)

        if kind.to_s == 'card'
          success(kind: 'card', link_token: link_token, link_card_url: Urls.link_card_url(link_token))
        else
          link_account(payment_method, ctid: ctid, request_id: request_id, link_token: link_token, platform: platform)
        end
      end

      def self.payment_method_for(store:, kind:)
        store.payment_methods.active.where(type: Spree::PaymentMethod::TYPE_PAYWAY_V2)
             .detect { |pm| pm.preferred_credentials_on_file_kind == kind }
      end

      # What the app offers under "Link": one option per kind the store has a method for, with that
      # method's name and icon, so admin controls both and a kind without a method isn't offered.
      def self.link_options(store:)
        Spree::PaymentSources::PaywayV2::KINDS.filter_map do |kind|
          payment_method = payment_method_for(store: store, kind: kind)
          next if payment_method.nil?

          { kind: kind, name: payment_method.name, icon_name: payment_method.preferences[:icon_name].presence, payment_method_id: payment_method.id }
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

        log(client, request_id)
        return failure(nil, client.error_message.presence || :link_request_failed) unless client.success?

        success(kind: 'account', link_token: link_token, deeplink: client.deeplink, qr_string: client.qr_string, qr_image: client.qr_image)
      rescue Faraday::Error => e
        failure(nil, e.message)
      end

      def log(client, request_id)
        VpagoLogger.log(
          label: 'Vpago::PaymentSources::StartLink#link_account',
          data: { request_id: request_id, payment_method_id: client.payment_method.id, success: client.success?, response: client.json_response.except('deeplink', 'qr_string', 'qr_image') }
        )
      end
    end
  end
end
