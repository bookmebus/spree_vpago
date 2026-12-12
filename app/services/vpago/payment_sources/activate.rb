module Vpago
  module PaymentSources
    # Finishes a link or renew attempt with what ABA reports for its request_id, never with the
    # callback body (unsigned). The callback job and the app's `confirm` both run this, often at
    # the same time, so it is idempotent by pwt.
    #
    # attempt: a decoded LinkToken hash. `payment_source_id` marks an existing item: a renewal, or
    # ABA's pushback after the customer changed the token in ABA Mobile.
    class Activate
      prepend Spree::ServiceModule::Base

      TOKEN_NOT_ISSUED = :token_not_issued
      CONNECTION_FAILED = :connection_failed

      def call(attempt:)
        attempt = attempt.to_h.symbolize_keys
        user = Spree.user_class.find_by(id: attempt[:user_id])
        payment_method = Spree::PaymentMethod.find_by(id: attempt[:payment_method_id])
        return failure(nil, :invalid_attempt) if user.nil? || payment_method.nil? || attempt[:request_id].blank?

        details = Vpago::PaywayV2::Credentials::TokenDetails.new(payment_method, request_id: attempt[:request_id]).call

        # Until the customer approves in ABA Mobile or submits the card form, there is no token
        # yet: `confirm` keeps polling and the callback job gives up quietly.
        return failure(nil, TOKEN_NOT_ISSUED) unless details.token_issued?
        return failure(nil, :ctid_mismatch) unless details.ctid == FindOrCreateCtid.call(user: user).value[:ctid]

        result = if attempt[:payment_source_id].present?
                   sync(user, details, attempt[:payment_source_id])
                 else
                   link(user, payment_method, details, attempt[:kind])
                 end

        log(attempt, result, details)
        result
      rescue Faraday::Error => e
        VpagoLogger.error(label: 'Vpago::PaymentSources::Activate failed', data: { request_id: attempt[:request_id], error_class: e.class.name, error_message: e.message })
        failure(nil, CONNECTION_FAILED)
      end

      private

      def link(user, payment_method, details, requested_kind)
        return failure(nil, :token_unavailable) if details.token_removed?

        source = Spree::PaymentSources::PaywayV2.find_by(gateway_payment_profile_id: details.pwt)
        return success(payment_source: source, created: false) if source.present? && source.user_id == user.id && source.active?
        # A removed token can't come back at ABA, and a pwt belonging to someone else is never ours to take.
        return failure(nil, :token_unavailable) if source.present?

        source = Spree::PaymentSources::PaywayV2.new(
          user: user,
          payment_method: payment_method,
          gateway_payment_profile_id: details.pwt,
          kind: details.kind.presence || requested_kind,
          state: 'active',
          default: !Spree::PaymentSources::PaywayV2.active.exists?(user_id: user.id),
          expires_at: details.expires_at,
          private_metadata: { 'ctid' => details.ctid, 'token_flag' => details.token_flag || payment_method.credentials_token_flag },
          public_metadata: { 'masked_number' => details.masked_number, 'card_type' => details.card_type, 'currency' => details.currency }.compact
        )
        source.save!
        success(payment_source: source, created: true)
      rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
        # The callback and `confirm` raced; the other one saved it.
        existing = Spree::PaymentSources::PaywayV2.find_by(gateway_payment_profile_id: details.pwt, user_id: user.id)
        existing ? success(payment_source: existing, created: false) : raise
      end

      # Applies ABA's current view of the token: removed, frozen, or active with its (renewed) expiry.
      def sync(user, details, payment_source_id)
        source = Spree::PaymentSources::PaywayV2.linked.find_by(id: payment_source_id, user_id: user.id)
        return failure(nil, :payment_source_not_found) if source.nil?
        return failure(nil, :pwt_mismatch) unless source.pwt == details.pwt

        if details.token_removed?
          source.mark_removed!
        elsif details.token_frozen?
          source.update!(state: 'frozen')
        else
          source.update!({ state: 'active', expires_at: details.expires_at }.compact)
        end
        success(payment_source: source, created: false)
      end

      def log(attempt, result, details)
        VpagoLogger.log(
          label: 'Vpago::PaymentSources::Activate',
          data: {
            user_id: attempt[:user_id],
            payment_method_id: attempt[:payment_method_id],
            request_id: attempt[:request_id],
            renewal: attempt[:payment_source_id].present?,
            payment_source_id: result.value&.dig(:payment_source)&.id,
            state: result.value&.dig(:payment_source)&.state,
            masked_number: details.masked_number,
            success: result.success?,
            error: result.error&.to_s
          }
        )
      end
    end
  end
end
