module Vpago
  module PaymentSources
    module PaywayV2
      # Asks PayWay for what the link page shows, now that the customer has it open:
      # - card: the signed link-card request, which the browser posts (link-card answers with ABA's
      #   own form, not JSON, so our server can't call it);
      # - account: ABA Mobile's deeplink and QR, from link-account, or from renew for a renewal.
      #
      # Asked on page load rather than when the app started the link, so every gateway and kind
      # reaches the app as the same link_url. The page is a GET, so it only reads the ctid StartLink
      # stored (a renewal uses the item's own).
      class BuildLinkPage
        prepend Spree::ServiceModule::Base

        # PayWay: the deeplink and qr_string expire 10 minutes after the request.
        APPROVAL_EXPIRES_IN = 10.minutes

        def call(payment_method:, attempt:, link_token:)
          user = Spree.user_class.find_by(id: attempt[:user_id])
          return failure(nil, :link_token_expired) if user.nil?

          if attempt[:kind] == 'card'
            link_card(payment_method, user, attempt, link_token)
          elsif attempt[:payment_source_id].present?
            renew_account(payment_method, user, attempt, link_token)
          else
            link_account(payment_method, user, attempt, link_token)
          end
        rescue Faraday::Error => e
          VpagoLogger.error(label: 'Vpago::PaymentSources::PaywayV2::BuildLinkPage failed', data: { request_id: attempt[:request_id], error_class: e.class.name, error_message: e.message })
          failure(nil, CONNECTION_FAILED)
        end

        private

        def link_card(payment_method, user, attempt, link_token)
          ctid = FindOrCreateCtid.stored_ctid(user)
          return failure(nil, :link_token_expired) if ctid.nil?

          card_form = Vpago::PaywayV2::Credentials::LinkCard.new(
            payment_method,
            ctid: ctid,
            request_id: attempt[:request_id],
            callback_url: Urls.callback_url(link_token),
            continue_success_url: Urls.link_success_url
          )

          log(attempt, kind: 'card')
          success(LinkPage.new(template: 'link_card', link_token: link_token, card_form: card_form))
        end

        def link_account(payment_method, user, attempt, link_token)
          ctid = FindOrCreateCtid.stored_ctid(user)
          return failure(nil, :link_token_expired) if ctid.nil?

          approval = request_approval(attempt, renewal: false) do
            Vpago::PaywayV2::Credentials::LinkAccount.new(
              payment_method,
              ctid: ctid,
              request_id: attempt[:request_id],
              callback_url: Urls.callback_url(link_token),
              # On web the page waits for the approval itself; there is no app to return to.
              return_deeplink_url: phone?(attempt) ? Urls.app_return_url(payment_method, link_token) : nil
            ).call
          end

          account_page(approval, attempt, link_token, renewal: false)
        end

        def renew_account(payment_method, user, attempt, link_token)
          source = Spree::PaymentSources::PaywayV2.linked.find_by(id: attempt[:payment_source_id], user: user, payment_method: payment_method)
          return failure(nil, :not_renewable) unless source&.renewable?

          approval = request_approval(attempt, renewal: true) do
            Vpago::PaywayV2::Credentials::Renew.new(payment_method, ctid: source.ctid, pwt: source.pwt, request_id: attempt[:request_id]).call
          end

          account_page(approval, attempt, link_token, renewal: true)
        end

        # ABA's answer is kept for as long as it is valid, so a reload (Android may recreate the
        # webview while ABA Mobile is in front) shows the same QR and countdown instead of asking
        # PayWay again with the same request_id.
        def request_approval(attempt, renewal:)
          cache_key = "vpago/payment_sources/link_approval/#{attempt[:request_id]}"
          cached = Rails.cache.read(cache_key)
          return success(cached) if cached

          client = yield
          log(attempt, kind: 'account', renewal: renewal, success: client.success?, response_status: client.json_response['status'])
          return failure(nil, client.error_message.presence || :link_request_failed) unless client.success?

          approval = { deeplink: client.deeplink, qr_string: client.qr_string, expires_at: APPROVAL_EXPIRES_IN.from_now }
          Rails.cache.write(cache_key, approval, expires_in: APPROVAL_EXPIRES_IN)
          success(approval)
        end

        # A renewal may answer with neither deeplink nor QR: ABA then asks the customer in ABA
        # Mobile itself, and the page only waits.
        def account_page(approval, attempt, link_token, renewal:)
          return approval unless approval.success?

          success(
            LinkPage.new(
              template: 'link_account',
              link_token: link_token,
              **approval.value,
              renewal: renewal,
              on_phone: phone?(attempt),
              bank_app_name: 'ABA Mobile',
              bank_logo_path: 'vpago/payway/aba_bank_logo.jpeg'
            )
          )
        end

        def phone?(attempt) = attempt[:platform].present? && attempt[:platform] != 'web'

        # Never the deeplink or QR: either one links an ABA account to this customer's profile.
        def log(attempt, **data)
          VpagoLogger.log(
            label: 'Vpago::PaymentSources::PaywayV2::BuildLinkPage',
            data: { user_id: attempt[:user_id], payment_method_id: attempt[:payment_method_id], request_id: attempt[:request_id], **data }
          )
        end
      end
    end
  end
end
