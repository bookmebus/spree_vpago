module Vpago
  module PaymentMethodDecorator # rubocop:disable Metrics/ModuleLength
    TYPE_PAYWAY = 'Spree::Gateway::Payway'.freeze
    TYPE_PAYWAY_V2 = 'Spree::Gateway::PaywayV2'.freeze
    TYPE_WINGSDK = 'Spree::Gateway::WingSdk'.freeze
    TYPE_ACLEDA = 'Spree::Gateway::Acleda'.freeze
    TYPE_ACLEDA_V2 = 'Spree::Gateway::AcledaV2'.freeze
    TYPE_ACLEDA_MOBILE = 'Spree::Gateway::AcledaMobile'.freeze
    TYPE_ACLEDA_MINI_APP = 'Spree::Gateway::AcledaMiniApp'.freeze
    TYPE_TRUE_MONEY = 'Spree::Gateway::TrueMoney'.freeze
    TYPE_VATTANAC = 'Spree::Gateway::Vattanac'.freeze
    TYPE_VATTANAC_MINI_APP = 'Spree::Gateway::VattanacMiniApp'.freeze
    TYPE_WING_MINI_APP = 'Spree::Gateway::WingMiniApp'.freeze
    TYPE_CASH_ON = 'Spree::PaymentMethod::CashOn'.freeze

    def self.prepended(base)
      base.preference :icon_name, :string, default: 'cheque'
      base.preference :app_scheme, :string
      base.include Vpago::PaymentMethodPlatforms
      base.include Vpago::PaymentMethodCurrencies
      base.belongs_to :vendor, class_name: 'Spree::Vendor', optional: true, inverse_of: :payment_methods

      def base.vpago_payments
        [
          Spree::PaymentMethod::TYPE_PAYWAY_V2,
          Spree::PaymentMethod::TYPE_PAYWAY,
          Spree::PaymentMethod::TYPE_WINGSDK,
          Spree::PaymentMethod::TYPE_ACLEDA,
          Spree::PaymentMethod::TYPE_ACLEDA_V2,
          Spree::PaymentMethod::TYPE_ACLEDA_MOBILE,
          Spree::PaymentMethod::TYPE_ACLEDA_MINI_APP,
          Spree::PaymentMethod::TYPE_VATTANAC,
          Spree::PaymentMethod::TYPE_VATTANAC_MINI_APP,
          Spree::PaymentMethod::TYPE_WING_MINI_APP,
          Spree::PaymentMethod::TYPE_TRUE_MONEY,
          Spree::PaymentMethod::TYPE_CASH_ON
        ]
      end
    end

    def enable_payout? = support_payout?
    def enable_pre_auth? = support_pre_auth? && self[:enable_pre_auth]
    def support_payout? = false
    def support_pre_auth? = false

    # The payment method must implement `check_transaction(payment)`.
    # The returned object should respond to `.success?`, and optionally `.failed?` and `.pending?`.
    def support_check_transaction_api?
      respond_to?(:check_transaction)
    end

    # TODO: we have already implement purchase for payway_v2.
    # make sure to implement this on other payment method as well.
    def purchase(_amount, _source, _gateway_options = {})
      ActiveMerchant::Billing::Response.new(true, 'Payway Gateway: Success')
    end

    def default_payout_profile
      nil
    end

    # Saved accounts and cards (Spree::PaymentSource) a customer links once and pays with later.
    # A gateway that offers them overrides these, as Spree::Gateway::PaywayV2 does.
    def support_payment_sources? = false

    # The "Link" choice this method offers (e.g. 'account', 'card'); nil when it offers none.
    def payment_source_link_kind = nil

    # Starting a link or renewal returns { kind, link_token, link_url }; the app opens link_url,
    # whose page this method builds (a Vpago::PaymentSources::LinkPage), and confirms with link_token.
    def start_payment_source_link(user:, platform: nil) = raise(::NotImplementedError)
    def renew_payment_source(payment_source, platform: nil) = raise(::NotImplementedError)
    def build_payment_source_link_page(attempt:, link_token:) = raise(::NotImplementedError)
    def check_payment_source_link(attempt) = raise(::NotImplementedError)
    def activate_payment_source(attempt) = raise(::NotImplementedError)
    def remove_payment_source(payment_source) = raise(::NotImplementedError)

    def vpago_payment?
      self.class.vpago_payments.include?(type)
    end

    def vapgo_checkout_service
      if type_payway?
        ::Vpago::Payway::Checkout
      elsif type_payway_v2?
        ::Vpago::PaywayV2::Checkout
      elsif type_wingsdk?
        ::Vpago::WingSdk::Checkout
      elsif type_acleda?
        ::Vpago::Acleda::Checkout
      end
    end

    def payment_request_updater
      if type_payway?
        ::Vpago::Payway::PaymentRequestUpdater
      elsif type_payway_v2?
        ::Vpago::PaywayV2::PaymentRequestUpdater
      elsif type_wingsdk?
        ::Vpago::WingSdk::PaymentRequestUpdater
      elsif type_acleda?
        ::Vpago::Acleda::PaymentRequestUpdater
      elsif type_acleda_mobile?
        ::Vpago::AcledaMobile::PaymentRequestUpdater
      elsif type_acleda_v2?
        ::Vpago::AcledaV2::PaymentRequestUpdater
      elsif type_vattanac?
        ::Vpago::Vattanac::PaymentRequestUpdater
      end
    end

    def type_acleda_mobile?
      type == Spree::PaymentMethod::TYPE_ACLEDA_MOBILE
    end

    def type_acleda?
      type == Spree::PaymentMethod::TYPE_ACLEDA
    end

    def type_acleda_v2?
      type == Spree::PaymentMethod::TYPE_ACLEDA_V2
    end

    def type_acleda_mini_app?
      type == Spree::PaymentMethod::TYPE_ACLEDA_MINI_APP
    end

    def type_payway?
      type == Spree::PaymentMethod::TYPE_PAYWAY
    end

    def type_payway_v2?
      type == Spree::PaymentMethod::TYPE_PAYWAY_V2
    end

    def type_wingsdk?
      type == Spree::PaymentMethod::TYPE_WINGSDK
    end

    def type_vattanac?
      type == Spree::PaymentMethod::TYPE_VATTANAC
    end

    def type_vattanac_mini_app?
      type == Spree::PaymentMethod::TYPE_VATTANAC_MINI_APP
    end

    def type_wing_mini_app?
      type == Spree::PaymentMethod::TYPE_WING_MINI_APP
    end

    def type_true_money?
      type == Spree::PaymentMethod::TYPE_TRUE_MONEY
    end

    def type_cash_on?
      type == Spree::PaymentMethod::TYPE_CASH_ON
    end

    def type_check?
      type == 'Spree::PaymentMethod::Check'
    end

    def can_redirect_to_app?
      preferred_app_scheme.present?
    end

    # @return [String] the image asset path, e.g. "payment_logos/payway-abapay-khqr.png"
    def payment_icon_path
      "payment_logos/#{preferred_icon_name.tr('_', ' ').parameterize}.png"
    end
  end
end

Spree::PaymentMethod.prepend(Vpago::PaymentMethodDecorator) unless Spree::PaymentMethod.included_modules.include?(Vpago::PaymentMethodDecorator)
