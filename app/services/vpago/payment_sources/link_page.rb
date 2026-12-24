module Vpago
  module PaymentSources
    # What the link page renders, built by a gateway's
    # Spree::PaymentMethod#build_payment_source_link_page. Gateways share the templates, so a new
    # bank fills these fields instead of adding pages, and the app never changes.
    #
    # template: 'link_card' (the bank's card form, posted by the browser from card_form) or
    # 'link_account' (approved in the bank's app: a QR on web, the app opened on a phone).
    LinkPage = Struct.new(
      :template,
      :link_token,
      :card_form,
      :deeplink,
      :qr_string,
      :expires_at,
      :renewal,
      :on_phone,
      :bank_app_name,
      :bank_logo_path
    )
  end
end
