# Which client platforms may list a payment method. Some methods only work on some clients: Google Pay
# through ABA PayWay calls `Android.openGooglePay` in any WebView, so it breaks in the iOS app.
#
# Stored as a bitmask in `preferred_platform_bits`; 0 means every platform.
module Vpago
  module PaymentMethodPlatforms
    extend ActiveSupport::Concern

    # Bit values are PERSISTED in payment method preferences and are a permanent contract.
    # Never renumber, reorder, or reuse a bit; a new platform takes the next free power of two.
    PLATFORM_BITS = {
      'android' => 1, # 1 << 0
      'ios' => 2,     # 1 << 1
      'web' => 4      # 1 << 2
    }.freeze

    # Every bit currently in use, for masking stored or posted values down to known platforms.
    KNOWN_PLATFORM_BITS = PLATFORM_BITS.values.reduce(:|).freeze

    included do
      preference :platform_bits, :integer, default: 0
    end

    class_methods do
      # `platform` as a client sends it; nil for a missing or unknown one.
      def normalize_platform(value)
        platform = value.to_s.strip.downcase
        PLATFORM_BITS.key?(platform) ? platform : nil
      end
    end

    def platforms
      bits = preferred_platform_bits.to_i
      PLATFORM_BITS.select { |_platform, bit| bits.anybits?(bit) }.keys
    end

    # Takes names, e.g. a multi-select's values; its hidden blank entry and unknown names are dropped.
    def platforms=(names)
      self.preferred_platform_bits = Array(names).sum { |name| PLATFORM_BITS[name.to_s.strip.downcase].to_i } & KNOWN_PLATFORM_BITS
    end

    # A restricted method needs an explicit matching platform: app builds released before the `platform`
    # param never send one, and must not be offered a method they can't complete.
    def available_on_platform?(platform)
      bits = preferred_platform_bits.to_i
      return true if bits.zero?

      bit = PLATFORM_BITS[platform.to_s]
      bit.present? && bits.anybits?(bit)
    end
  end
end
