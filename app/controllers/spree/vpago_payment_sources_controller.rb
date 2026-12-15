module Spree
  # Browser-facing half of linking a saved ABA account or card: PayWay's card page and callback.
  # These pages have no signed-in user (the app opens them in a webview, ABA calls back server to
  # server), so every request is authorized by the signed link token
  # (Vpago::PaymentSources::LinkToken) instead. A gateway with its own pages adds its own actions.
  class VpagoPaymentSourcesController < ApplicationController
    layout 'vpago_payment_sources'

    skip_before_action :verify_authenticity_token, only: :callback

    # GET ?token=
    def link_card
      result = Vpago::PaymentSources::PaywayV2::BuildLinkCardForm.call(link_token: params[:token])
      return render :link_expired, status: :unprocessable_entity unless result.success?

      @link_card = result.value[:link_card]
    end

    # GET: where ABA's card page sends the browser after the card is saved. The app's webview
    # closes on this path and calls `confirm`.
    def link_card_done; end

    # POST from ABA. Always 200, so ABA doesn't keep retrying a callback we have nothing to do with.
    def callback
      Vpago::PaymentSources::PaywayV2::ReceiveCallback.call(link_token: params[:token], request_id: params[:request_id], pwt: params.dig(:payment_credential, :pwt))
      render json: { status: :ok }, status: :ok
    end
  end
end
