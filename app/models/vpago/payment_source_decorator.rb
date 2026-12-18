module Vpago
  # Rules every saved account or card shares, whatever its gateway: the state, expiry and default
  # columns live on spree_payment_sources, and a customer has one default across all of them, so
  # checkout always knows which item to preselect.
  module PaymentSourceDecorator
    STATES = %w[active frozen removed].freeze

    def self.prepended(base)
      # override: core hardcodes 'Spree::User'; follow the configured user class like the rest of Spree.
      base.belongs_to :user, class_name: Spree.user_class.to_s, optional: true

      base.validates :state, inclusion: { in: STATES }

      base.before_create :default_when_first
      base.after_save :ensure_one_default, if: :saved_change_to_is_default?

      base.scope :active, -> { where(state: 'active') }
      # Still linked at the gateway: what the user sees and can remove.
      base.scope :linked, -> { where(state: %w[active frozen]) }
      base.scope :usable, -> { active.where('expires_at IS NULL OR expires_at > ?', Time.current) }
    end

    def masked_number = public_metadata['masked_number']
    def card_type = public_metadata['card_type']
    def currency = public_metadata['currency']

    def active? = state == 'active'
    def removed? = state == 'removed'

    # Computed, never stored: a gateway can extend an item's expiry (ABA does on every payment
    # and renewal), so a stored flag would drift from the gateway's view.
    def expired?
      expires_at.present? && expires_at <= Time.current
    end

    def usable? = active? && !expired?

    def renewable? = false

    private

    # Hands the default to the user's newest usable item, so checkout never preselects one that
    # can't pay.
    def deactivate!(new_state)
      was_default = is_default
      update!(state: new_state, is_default: false)
      Spree::PaymentSource.usable.where(user_id: user_id).order(created_at: :desc).first&.update!(is_default: true) if was_default
    end

    def default_when_first
      self.is_default = true unless Spree::PaymentSource.usable.exists?(user_id: user_id)
    end

    def ensure_one_default
      return unless is_default

      Spree::PaymentSource.where(user_id: user_id, is_default: true).where.not(id: id).update_all(is_default: false)
    end
  end
end

Spree::PaymentSource.prepend(Vpago::PaymentSourceDecorator) unless Spree::PaymentSource.included_modules.include?(Vpago::PaymentSourceDecorator)
