module Vpago
  module PaymentSources
    module PaywayV2
      # Finishes a link or renew attempt with what ABA reports for its request_id, never with the
      # callback body (unsigned). The callback job and the app's `confirm` both run this, often at
      # the same time, so it is idempotent by pwt.
      #
      # attempt: a decoded LinkToken hash. `payment_source_id` marks an existing item: a renewal, or
      # ABA's pushback after the customer changed the token in ABA Mobile.
      class Activate
        prepend Spree::ServiceModule::Base

        # Whether ABA's answer finishes the attempt; CheckLink asks the same without saving.
        def self.approved?(details, attempt)
          removed_item?(details, attempt) || (details.token_issued? && renewal_approved?(details, attempt))
        end

        # ABA may leave out the pwt and ctid of a token the customer removed in ABA Mobile. An existing
        # item's attempt already names it, so ABA's answer for our request_id is enough to remove it.
        def self.removed_item?(details, attempt)
          attempt[:payment_source_id].present? && details.success? && details.token_removed?
        end

        # ABA can report the current token, with its old expiry, before the customer approves a
        # renewal. Comparing with the expiry the renewal started from (not the item's, which ABA's
        # pushback may already have moved) tells the two apart. Pushbacks carry no such expiry.
        def self.renewal_approved?(details, attempt)
          return true if attempt[:previous_expires_at].blank?

          details.expires_at.present? && details.expires_at.to_i > attempt[:previous_expires_at].to_i
        end

        def call(payment_method:, attempt:)
          attempt = attempt.to_h.symbolize_keys
          user = Spree.user_class.find_by(id: attempt[:user_id])
          return failure(nil, :invalid_attempt) if user.nil? || attempt[:request_id].blank?

          details = Vpago::PaywayV2::Credentials::TokenDetails.new(payment_method, request_id: attempt[:request_id]).call

          # No token until the customer approves in ABA Mobile or submits the card form.
          return failure(nil, TOKEN_NOT_ISSUED) unless details.token_issued? || self.class.removed_item?(details, attempt)

          result = if attempt[:payment_source_id].present?
                     sync(user, details, attempt)
                   else
                     link(user, payment_method, details, attempt[:kind])
                   end

          log(attempt, result, details)
          result
        rescue Faraday::Error => e
          VpagoLogger.error(label: 'Vpago::PaymentSources::PaywayV2::Activate failed', data: { request_id: attempt[:request_id], error_class: e.class.name, error_message: e.message })
          failure(nil, CONNECTION_FAILED)
        end

        private

        # The kind comes from the attempt: the endpoint we called (link-account or link-card) decides
        # it, so it doesn't depend on how ABA spells the token's `type`.
        def link(user, payment_method, details, kind)
          return failure(nil, :ctid_mismatch) unless details.ctid == FindOrCreateCtid.stored_ctid(user)
          return failure(nil, :token_unavailable) if details.token_removed?

          source = Spree::PaymentSources::PaywayV2.find_by(gateway_payment_profile_id: details.pwt)
          return success(payment_source: source, created: false) if source.present? && source.user_id == user.id && source.active?
          # A removed token can't come back at ABA, and a pwt belonging to someone else is never ours to take.
          return failure(nil, :token_unavailable) if source.present?

          source = Spree::PaymentSources::PaywayV2.new(
            user: user,
            payment_method: payment_method,
            gateway_payment_profile_id: details.pwt,
            kind: kind,
            state: 'active',
            expires_at: details.expires_at,
            private_metadata: { 'ctid' => details.ctid, 'token_flag' => details.credential_token_flag }.compact,
            public_metadata: { 'masked_number' => details.masked_number, 'card_type' => details.card_type, 'currency' => details.credential_currency }.compact
          )
          source.save!
          success(payment_source: source, created: true)
        rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
          # The callback and `confirm` raced; the other one saved it.
          existing = Spree::PaymentSources::PaywayV2.find_by(gateway_payment_profile_id: details.pwt, user_id: user.id)
          existing ? success(payment_source: existing, created: false) : raise
        end

        # Checked against the item's own ctid, not the user's current one, so a ctid the user got
        # later never blocks syncing items linked before it.
        def sync(user, details, attempt)
          source = Spree::PaymentSources::PaywayV2.linked.find_by(id: attempt[:payment_source_id], user_id: user.id)
          return failure(nil, :payment_source_not_found) if source.nil?

          # Only a removed token gets here without a pwt (see .removed_item?).
          if details.pwt.nil?
            source.mark_removed!
            return success(payment_source: source, created: false)
          end

          return failure(nil, :ctid_mismatch) unless source.ctid == details.ctid
          return failure(nil, :pwt_mismatch) unless source.pwt == details.pwt
          return failure(nil, TOKEN_NOT_ISSUED) unless self.class.renewal_approved?(details, attempt)

          source.apply_token_details!(details)
          success(payment_source: source, created: false)
        end

        def log(attempt, result, details)
          VpagoLogger.log(
            label: 'Vpago::PaymentSources::PaywayV2::Activate',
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
end
