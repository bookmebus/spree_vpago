module Spree
  module PaymentSources
    # An ABA account or card the user linked through PayWay Credentials on File.
    # `gateway_payment_profile_id` holds the PayWay token (pwt); the core uniqueness
    # validation on it is why a row only exists once ABA has issued a token: link
    # attempts are tracked by a signed link token instead (see Vpago::PaymentSources::LinkToken).
    class PaywayV2 < Spree::PaymentSource
      KINDS = %w[account card].freeze
      # frozen: the customer froze the token in ABA Mobile. It stays in their list but can't pay
      # until ABA reports it active again.
      STATES = %w[active frozen removed].freeze

      # Core hardcodes 'Spree::User'; follow the configured user class like the rest of Spree.
      belongs_to :user, class_name: Spree.user_class.to_s

      validates :user, :payment_method, :gateway_payment_profile_id, presence: true
      validates :kind, inclusion: { in: KINDS }
      validates :state, inclusion: { in: STATES }

      after_save :ensure_one_default

      scope :active, -> { where(state: 'active') }
      # Still linked at ABA: what the user sees and can remove.
      scope :linked, -> { where(state: %w[active frozen]) }
      scope :usable, -> { active.where('expires_at IS NULL OR expires_at > ?', Time.current) }
      scope :accounts, -> { where(kind: 'account') }
      scope :cards, -> { where(kind: 'card') }
      scope :default, -> { where(default: true) }

      def pwt = gateway_payment_profile_id
      def ctid = private_metadata['ctid']
      def token_flag = private_metadata['token_flag']
      def masked_number = public_metadata['masked_number']
      def card_type = public_metadata['card_type']
      def currency = public_metadata['currency']

      def account? = kind == 'account'
      def card? = kind == 'card'
      def active? = state == 'active'
      def removed? = state == 'removed'

      # Computed, never stored: ABA extends an account's expiry on every successful
      # payment and renewal, so a stored flag would drift from ABA's view.
      def expired?
        expires_at.present? && expires_at <= Time.current
      end

      def usable? = active? && !expired?

      # ABA only offers renewal for account tokens; card tokens don't expire this way.
      def renewable? = account? && active?

      ACCOUNT_TOKEN_LIFETIME = 90.days

      # ABA keeps an account token for 90 days after its last successful transaction too, not only
      # after linking or renewal. Without this, a customer who pays every week would still see the
      # account hidden at checkout on day 90 and be asked to renew a token ABA still accepts.
      # Never shortens: a renewal can already have pushed the expiry further out.
      def extend_expiry_after_payment!(paid_at = Time.current)
        return unless account? && expires_at.present?

        new_expires_at = paid_at + ACCOUNT_TOKEN_LIFETIME
        update!(expires_at: new_expires_at) if new_expires_at > expires_at
      end

      # Hands the default to the user's newest active item, so checkout still preselects one.
      def mark_removed!
        was_default = default
        update!(state: 'removed', default: false)
        self.class.active.where(user_id: user_id).order(created_at: :desc).first&.update!(default: true) if was_default
      end

      private

      def ensure_one_default
        return unless user_id && default

        self.class.where(user_id: user_id, default: true).where.not(id: id).update_all(default: false)
      end
    end
  end
end
