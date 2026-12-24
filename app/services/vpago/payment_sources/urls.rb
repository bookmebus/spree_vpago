module Vpago
  module PaymentSources
    # Account-level pages have no order, so they use one fixed host rather than a tenant's (see
    # Vpago::OrderDecorator#payment_host). PAYMENT_BASE_URL must be this server: the web client
    # doesn't proxy these pages.
    module Urls
      module_function

      def base_url = ENV.fetch('PAYMENT_BASE_URL')

      # The one page the app opens to link or renew, whatever the gateway and kind. It carries the
      # API request's locale, since the page has no signed-in user to read it from.
      def link_url(link_token)
        "#{base_url}/vpago_payment_sources/link?#{{ token: link_token, locale: I18n.locale }.to_query}"
      end

      def link_status_url(link_token)
        "#{base_url}/vpago_payment_sources/link_status?#{{ token: link_token }.to_query}"
      end

      # Where a finished link ends: the app's webview closes on this path, and on web the page
      # tells the iframe's parent.
      def link_success_url
        "#{base_url}/vpago_payment_sources/link_success"
      end

      def callback_url(link_token)
        "#{base_url}/vpago_payment_sources/callback?#{{ token: link_token }.to_query}"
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
