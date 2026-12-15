module Vpago
  module VpagoPaymentSourcesHelper
    # The bank's QR drawn here rather than in the app, so a gateway's QR needs no app release.
    def vpago_link_qr_svg(qr_string)
      RQRCode::QRCode.new(qr_string).as_svg(module_size: 4, standalone: true, use_path: true, viewbox: true, svg_attributes: { class: 'vpago-link-qr', role: 'img' }).html_safe
    end

    # On a phone the QR is the fallback for the bank's app on another phone.
    def vpago_link_scan_message(link_page)
      key = if link_page.on_phone then :scan_on_any_phone_html
            elsif link_page.renewal then :scan_to_renew_html
            else :scan_to_link_html
            end

      vpago_link_message(key, link_page)
    end

    def vpago_link_approve_message(link_page) = vpago_link_message(:approve_in_app_html, link_page)

    private

    # The bank's app name in bold; key must end in _html, so the rest of the text is still escaped.
    def vpago_link_message(key, link_page)
      t(key, scope: 'spree.vpago.payment_sources.link', app: content_tag(:strong, link_page.bank_app_name))
    end
  end
end
