module Spree
  module PaymentSources
    # An ABA account or card the user linked through PayWay Credentials on File.
    # `gateway_payment_profile_id` holds the PayWay token (pwt); the core uniqueness
    # validation on it is why a row only exists once ABA has issued a token: link
    # attempts are tracked by a signed link token instead (see Vpago::PaymentSources::LinkToken).
    # State, expiry and default rules shared with other gateways: Vpago::PaymentSourceDecorator.
    class PaywayV2 < Spree::PaymentSource
      KINDS = %w[account card].freeze
      ACCOUNT_TOKEN_LIFETIME = 90.days

      # The pwt charges the customer with no PIN, so it isn't readable from the database (BI tools,
      # backups) without the host app's ActiveRecord encryption keys. Deterministic so
      # find_by(gateway_payment_profile_id:) and the unique index keep matching.
      encrypts :gateway_payment_profile_id, deterministic: true

      validates :user, :payment_method, :gateway_payment_profile_id, presence: true
      # Core's uniqueness check is declared on Spree::PaymentSource, which queries without this
      # class's encryption and so never matches; this one compares the encrypted values.
      validates :gateway_payment_profile_id, uniqueness: { scope: :type }
      validates :kind, inclusion: { in: KINDS }

      def pwt = gateway_payment_profile_id
      def ctid = private_metadata['ctid']
      def token_flag = private_metadata['token_flag']

      def account? = kind == 'account'
      def card? = kind == 'card'

      # override: ABA only offers renewal for account tokens; card tokens don't expire this way.
      def renewable? = account? && active?

      # ABA keeps an account token for 90 days after its last successful transaction too, not only
      # after linking or renewal. Without this, a customer who pays every week would still see the
      # account hidden at checkout on day 90 and be asked to renew a token ABA still accepts.
      # Never shortens: a renewal can already have pushed the expiry further out.
      def extend_expiry_after_payment!(paid_at = Time.current)
        return unless account? && expires_at.present?

        new_expires_at = paid_at + ACCOUNT_TOKEN_LIFETIME
        update!(expires_at: new_expires_at) if new_expires_at > expires_at
      end

      # ABA's current view of the token, read through Get token details. frozen: the customer froze
      # it in ABA Mobile; it stays in their list but can't pay until ABA reports it active again.
      def apply_token_details!(details)
        if details.token_removed?
          mark_removed!
        elsif details.token_frozen?
          deactivate!('frozen')
        else
          update!({ state: 'active', expires_at: details.expires_at }.compact)
        end
      end

      def mark_removed! = deactivate!('removed')
    end
  end
end
