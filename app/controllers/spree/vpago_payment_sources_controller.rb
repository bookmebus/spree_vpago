module Spree
  # Browser-facing half of linking a saved ABA account or card. These pages have no signed-in
  # user (the app opens them in a webview, ABA calls back server to server), so every request
  # is authorized by the signed link token (Vpago::PaymentSources::LinkToken) instead.
  class VpagoPaymentSourcesController < ApplicationController
    layout 'vpago_payment_sources'

    skip_before_action :verify_authenticity_token, only: :callback

    # GET ?token=: posts the PayWay card form from the customer's browser, because link-card
    # answers with ABA's own card entry page rather than JSON.
    def link_card
      attempt = Vpago::PaymentSources::LinkToken.decode(params[:token])
      return render_link_expired unless attempt && attempt[:kind] == 'card' && attempt[:payment_source_id].blank?

      payment_method = Spree::PaymentMethod.find_by(id: attempt[:payment_method_id])
      user = Spree.user_class.find_by(id: attempt[:user_id])
      return render_link_expired if payment_method.nil? || user.nil?

      @link_card = Vpago::PaywayV2::Credentials::LinkCard.new(
        payment_method,
        ctid: Vpago::PaymentSources::FindOrCreateCtid.call(user: user).value[:ctid],
        request_id: attempt[:request_id],
        callback_url: Vpago::PaymentSources::Urls.callback_url(params[:token]),
        continue_success_url: Vpago::PaymentSources::Urls.link_card_done_url
      )

      VpagoLogger.log(label: 'Spree::VpagoPaymentSourcesController#link_card', data: { user_id: user.id, payment_method_id: payment_method.id, request_id: attempt[:request_id] })
    end

    # GET: where ABA's card page sends the browser after the card is saved. The app's webview
    # closes on this path and calls `confirm`.
    def link_card_done; end

    # POST from ABA after a link, a renewal, or a change the customer made in ABA Mobile. Unsigned,
    # so the body is never saved: it only decides which attempt to check, and the job asks ABA for
    # the token. Always 200 so ABA doesn't keep retrying a callback we have nothing to do with.
    def callback
      attempt = Vpago::PaymentSources::LinkToken.decode(params[:token]) || pushback_attempt

      VpagoLogger.log(
        label: 'Spree::VpagoPaymentSourcesController#callback',
        data: { request_id: attempt&.dig(:request_id), with_link_token: params[:token].present?, enqueued: attempt.present? }
      )

      Vpago::PaymentSourceActivatorJob.perform_later(attempt.stringify_keys) if attempt
      render json: { status: :ok }, status: :ok
    end

    private

    # Renewals (the renew API takes no callback_url) and changes made in ABA Mobile (remove,
    # freeze, unfreeze) arrive at the profile's pushback URL without our link token. The pwt only
    # picks which of our items to recheck; Activate then asks ABA for that token's current status.
    def pushback_attempt
      pwt = params.dig(:payment_credential, :pwt)
      request_id = params[:request_id]
      return if pwt.blank? || request_id.blank?

      source = Spree::PaymentSources::PaywayV2.linked.find_by(gateway_payment_profile_id: pwt.to_s)
      return if source.nil?

      { user_id: source.user_id, payment_method_id: source.payment_method_id, kind: source.kind, request_id: request_id.to_s, payment_source_id: source.id }
    end

    def render_link_expired
      render :link_expired, status: :unprocessable_entity
    end
  end
end
