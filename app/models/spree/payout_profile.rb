module Spree
  class PayoutProfile < Base
    acts_as_paranoid

    has_many :payouts, class_name: 'Spree::Payout', inverse_of: :payout_profile
    has_many :payout_profile_products, class_name: 'Spree::PayoutProfileProduct', inverse_of: :payout_profile
    has_many :products, class_name: 'Spree::Product', through: :payout_profile_products

    has_many :payout_profile_shipping_methods,
             class_name: 'Spree::PayoutProfileShippingMethod',
             inverse_of: :payout_profile

    has_many :shipping_methods, class_name: 'Spree::ShippingMethod', through: :payout_profile_shipping_methods

    belongs_to :vendor, class_name: 'Spree::Vendor', optional: true, inverse_of: :payout_profiles

    preference :currency, :string, default: 'USD'

    validates :type, presence: true
    validates :name, presence: true
    validates :bank_account_number, presence: true, uniqueness: { scope: %i[type vendor_id] }
    validate :validate_preferred_currency

    scope :payway, -> { where(type: 'Spree::PayoutProfiles::PaywayV2') }
    scope :verified, -> { where.not(verified_at: nil) }
    scope :active, -> { where(active: true) }

    before_save :ensure_default_exists_and_clear_vendor
    before_destroy :confirm_destroyable

    after_update :clear_default_cache, if: :default?

    self.whitelisted_ransackable_attributes = %w[name vendor_id]

    def self.default
      Rails.cache.fetch("default_payout_account/#{name.underscore}") do
        find_by(type: name, default: true)
      end
    end

    def clear_default_cache
      Rails.cache.delete("default_payout_account/#{self.class.name.underscore}")
    end

    def bank_name
      'None'
    end

    def currency
      preferred_currency.to_s.strip.upcase.presence || 'USD'
    end

    def supports_currency?(code)
      normalized = code.to_s.strip.upcase
      normalized.present? && currency == normalized
    end

    def display_name
      display_name = name

      bank_info = [bank_name, bank_account_number].compact.join(' - ')
      display_name += " (#{bank_info})" unless bank_info.empty?

      display_name
    end

    def verified?
      verified_at.present?
    end

    def receivable?
      verified? && active?
    end

    def registered_in_bank?
      true
    end

    def allow_to_verify_with_bank?
      true
    end

    def verify!(response_data)
      update_columns(
        verified_at: DateTime.current,
        response_data: response_data
      )
    end

    def reset_verification!
      update_columns(
        verified_at: nil
      )
    end

    def can_be_deleted?
      self.class.where.not(id: id, type: type).any?
    end

    private

    def validate_preferred_currency
      code = preferred_currency.to_s.strip.upcase
      return if code.blank? || ::Money::Currency.find(code).present?

      errors.add(:preferred_currency, :inclusion, value: code)
    end

    def ensure_default_exists_and_clear_vendor
      if default?
        self.class.where.not(id: id, type: type).update_all(default: false)
        self.vendor_id = nil
      elsif self.class.where(default: true, type: type).count.zero?
        self.default = true
        self.vendor_id = nil
      end
    end

    def confirm_destroyable
      return if can_be_deleted?

      errors.add(:base, :cannot_destroy_only_payout_profile)
      throw(:abort)
    end
  end
end
