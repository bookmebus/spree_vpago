# Which currencies a payment method may settle in. Bank gateways default to `['USD']`
# (fail-closed) so a gateway never receives a KHR order until an admin explicitly enables KHR.
# Non-bank methods (StoreCredit, CashOn, Check) default to `[]` (all currencies) unless restricted.
module Vpago
  module PaymentMethodCurrencies
    extend ActiveSupport::Concern

    DEFAULT_SUPPORTED_CURRENCIES = %w[USD].freeze
    UNRESTRICTED_CURRENCY_TYPES = %w[
      Spree::PaymentMethod::StoreCredit
      Spree::PaymentMethod::CashOn
      Spree::PaymentMethod::Check
    ].freeze

    included do
      preference :supported_currencies, :array, default: DEFAULT_SUPPORTED_CURRENCIES

      # Re-bind the generated preference default/getter so non-bank methods start unrestricted (`[]`)
      # while every bank gateway defaults to `['USD']`.
      define_method :preferred_supported_currencies_default do
        unrestricted_currency_method? ? [] : DEFAULT_SUPPORTED_CURRENCIES.dup
      end

      define_method :preferred_supported_currencies do
        preferences.fetch(:supported_currencies) { preferred_supported_currencies_default }
      end

      validate :validate_supported_currencies
    end

    class_methods do
      # `currency` as a client sends it; nil for a missing or unknown ISO currency code.
      def normalize_currency(value)
        code = value.to_s.strip.upcase
        return nil if code.blank?

        ::Money::Currency.find(code)&.iso_code
      end
    end

    def supported_currencies
      Array(preferred_supported_currencies).map { |code| code.to_s.strip.upcase }.compact_blank.uniq
    end

    # Takes ISO currency codes, e.g. from checkboxes; a hidden blank entry is dropped.
    # An unknown code keeps the current list and fails validation so a typo never silently
    # alters which currencies a gateway accepts.
    def supported_currencies=(codes)
      normalized = Array(codes).map { |code| code.to_s.strip.upcase }.compact_blank.uniq
      @unknown_currency_codes = normalized.reject { |code| ::Money::Currency.find(code).present? }
      return if @unknown_currency_codes.any?

      self.preferred_supported_currencies = normalized
    end

    def supports_currency?(currency)
      code = self.class.normalize_currency(currency)
      return false if code.blank?

      configured = supported_currencies
      return true if unrestricted_currency_method? && configured.empty?

      configured.include?(code)
    end

    def unrestricted_currency_method?
      UNRESTRICTED_CURRENCY_TYPES.any? do |type_name|
        klass = type_name.safe_constantize
        klass.present? && is_a?(klass)
      end
    end

    private

    def validate_supported_currencies
      if @unknown_currency_codes.present?
        errors.add(:supported_currencies, :inclusion, value: @unknown_currency_codes.join(', '))
        return
      end

      invalid = Array(preferred_supported_currencies).filter_map do |code|
        normalized = code.to_s.strip.upcase
        normalized if normalized.present? && ::Money::Currency.find(normalized).nil?
      end
      return if invalid.empty?

      errors.add(:supported_currencies, :inclusion, value: invalid.join(', '))
    end
  end
end
