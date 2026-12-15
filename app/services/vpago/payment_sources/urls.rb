module Vpago
  module PaymentSources
    # Account-level pages have no order, so they use one fixed host rather than a tenant's (see
    # Vpago::OrderDecorator#payment_host). PAYMENT_BASE_URL must be this server: the web client
    # doesn't proxy these pages.
    module Urls
      module_function

      def base_url = ENV.fetch('PAYMENT_BASE_URL')

      def callback_url(link_token)
        "#{base_url}/vpago_payment_sources/callback?#{{ token: link_token }.to_query}"
      end

      def link_card_url(link_token)
        "#{base_url}/vpago_payment_sources/link_card?#{{ token: link_token }.to_query}"
      end

      def link_card_done_url
        "#{base_url}/vpago_payment_sources/link_card_done"
      end

      # Where ABA Mobile's "Close" button sends the user: the app's Payment Methods screen,
      # which confirms the link with the token.
      def app_return_url(payment_method, link_token)
        scheme = payment_method.preferred_app_scheme
        return if scheme.blank?

        "#{scheme}://#{URI(base_url).host}/account/payment-methods?#{{ link_token: link_token }.to_query}"
      end
    end
  end
end
