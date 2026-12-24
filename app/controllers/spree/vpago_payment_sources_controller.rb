module Spree
  # Browser-facing half of linking a saved account or card: the link page the app opens (in a
  # webview, or an iframe on web) and the gateway's callback. These have no signed-in user, so every
  # request is authorized by the signed link token (Vpago::PaymentSources::LinkToken) instead.
  #
  # The page is the gateway's (Spree::PaymentMethod#build_payment_source_link_page), so the app
  # handles every gateway and kind the same way: open link_url, close on link_success.
  class VpagoPaymentSourcesController < ApplicationController
    layout 'vpago_payment_sources'
    helper 'vpago/vpago_payment_sources'

    skip_before_action :verify_authenticity_token, only: :callback
    before_action :load_link_attempt, only: %i[link link_status]
    around_action :use_requested_locale, only: %i[link link_success]
    after_action :allow_iframe_embedding, only: %i[link link_success]

    # GET ?token=&locale=
    def link
      return render :link_expired, status: :unprocessable_entity if @payment_method.nil?

      result = @payment_method.build_payment_source_link_page(attempt: @attempt, link_token: params[:token])
      return render_link_failure(result) unless result.success?

      @link_page = result.value
      render @link_page.template
    end

    # GET ?token=: polled by the link page while the customer approves in the bank's app. Only asks
    # the gateway, as checkout's check_transaction does; the app's `confirm` saves the item.
    def link_status
      return render json: { status: :expired }, status: :unprocessable_entity if @payment_method.nil?

      result = @payment_method.check_payment_source_link(@attempt)
      status = if result.success? then :linked
               elsif Vpago::PaymentSources.pending?(result) then :pending
               else :failed
               end

      render json: { status: status }
    end

    # GET: where a finished link ends, from the gateway's card form or the link page.
    def link_success; end

    # POST from ABA. Always 200, so ABA doesn't keep retrying a callback we have nothing to do with.
    def callback
      Vpago::PaymentSources::PaywayV2::ReceiveCallback.call(link_token: params[:token], request_id: params[:request_id], pwt: params.dig(:payment_credential, :pwt))
      render json: { status: :ok }, status: :ok
    end

    private

    # Leaves @payment_method nil for an expired or tampered token, or a method turned off meanwhile.
    def load_link_attempt
      @attempt = Vpago::PaymentSources::LinkToken.decode(params[:token])
      payment_method = @attempt && Spree::PaymentMethod.find_by(id: @attempt[:payment_method_id])
      @payment_method = payment_method if payment_method&.active? && payment_method.support_payment_sources?
    end

    def render_link_failure(result)
      return render :link_expired, status: :unprocessable_entity if result.error.value == :link_token_expired

      @error_message = result.error.to_s
      render :link_failed, status: :unprocessable_entity
    end

    # The page has no signed-in user, so its language comes with the link (see Urls.link_url).
    def use_requested_locale(&)
      locale = params[:locale].to_s
      I18n.with_locale(I18n.available_locales.map(&:to_s).include?(locale) ? locale : I18n.locale, &)
    end

    # The web app shows the link page in an iframe, from another origin, as it does checkout
    # (VpagoPaymentsController): Rails' default SAMEORIGIN header would leave the frame blank.
    def allow_iframe_embedding
      response.headers.delete('X-Frame-Options')
    end
  end
end
