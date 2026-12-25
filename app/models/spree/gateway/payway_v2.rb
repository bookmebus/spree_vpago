module Spree
  class Gateway::PaywayV2 < PaymentMethod
    ABAPAY_KHQR_DEEPLINK_OPTIONS = %w[open_both open_deeplink_only open_checkout_url_only].freeze
    PAYMENT_OPTIONS = %w[abapay_khqr_deeplink abapay_khqr cards wechat alipay google_pay].freeze
    KHR_UNSUPPORTED_PAYMENT_OPTIONS = %w[wechat alipay].freeze

    preference :host, :string
    preference :api_key, :string
    preference :merchant_id, :string
    preference :payment_option, :string, default: 'abapay_khqr_deeplink'
    preference :transaction_fee_fix, :string
    preference :transaction_fee_percentage, :string
    preference :public_key, :text
    preference :abapay_khqr_deeplink_option, :string, default: 'open_both'

    # Credentials on File: the method a customer links (and later pays with) an ABA account
    # or a card through. Blank means this method takes no part in it.
    preference :credentials_on_file_kind, :string
    # Currency items are linked in, and the only one they can pay. Blank means USD, so the admin
    # form stays empty on methods that link nothing.
    preference :credentials_currency, :string
    DEFAULT_CREDENTIALS_CURRENCY = 'USD'.freeze

    # For reviewing purpose, not used in actual flow
    preference :reviewing_mode, :boolean, default: false

    validates :preferred_public_key, presence: true, if: :enable_pre_auth?
    validates :preferred_abapay_khqr_deeplink_option, inclusion: { in: ABAPAY_KHQR_DEEPLINK_OPTIONS }, if: :abapay_khqr_deeplink?
    validates :preferred_payment_option, inclusion: { in: PAYMENT_OPTIONS }
    validates :preferred_credentials_on_file_kind, inclusion: { in: Spree::PaymentSources::PaywayV2::KINDS }, allow_blank: true
    validates :preferred_credentials_currency, inclusion: { in: %w[USD KHR] }, allow_blank: true, if: :credentials_on_file?
    validate :validate_khr_payment_option

    # ABA PayWay does not settle WeChat Pay or Alipay transactions in KHR.
    def supports_currency?(currency)
      return false if self.class.normalize_currency(currency) == 'KHR' && khr_unsupported_payment_option?

      super
    end

    def khr_unsupported_payment_option?
      KHR_UNSUPPORTED_PAYMENT_OPTIONS.include?(preferred_payment_option)
    end

    def credentials_on_file?
      preferred_credentials_on_file_kind.present?
    end

    # override: true even with no kind set, so items linked before admin cleared it still sync and can be removed.
    def support_payment_sources? = true

    # override
    def payment_source_link_kind = preferred_credentials_on_file_kind.presence

    # override
    def start_payment_source_link(user:, platform: nil)
      Vpago::PaymentSources::PaywayV2::StartLink.call(payment_method: self, user: user, platform: platform)
    end

    # override
    def renew_payment_source(payment_source, platform: nil)
      Vpago::PaymentSources::PaywayV2::StartRenew.call(payment_source: payment_source, platform: platform)
    end

    # override
    def build_payment_source_link_page(attempt:, link_token:)
      Vpago::PaymentSources::PaywayV2::BuildLinkPage.call(payment_method: self, attempt: attempt, link_token: link_token)
    end

    # override
    def check_payment_source_link(attempt)
      Vpago::PaymentSources::PaywayV2::CheckLink.call(payment_method: self, attempt: attempt)
    end

    # override
    def activate_payment_source(attempt)
      Vpago::PaymentSources::PaywayV2::Activate.call(payment_method: self, attempt: attempt)
    end

    # override
    def remove_payment_source(payment_source)
      Vpago::PaymentSources::PaywayV2::Remove.call(payment_source: payment_source)
    end

    def credentials_currency
      preferred_credentials_currency.presence || DEFAULT_CREDENTIALS_CURRENCY
    end

    def reviewing_mode?
      preferred_reviewing_mode
    end

    # override: partial to render in admin
    def method_type
      'payway_v2'
    end

    def abapay_khqr_deeplink?
      preferred_payment_option == 'abapay_khqr_deeplink'
    end

    def open_abapay_deeplink?
      preferred_abapay_khqr_deeplink_option.in?(%w[open_both open_deeplink_only])
    end

    def open_checkout_url?
      preferred_abapay_khqr_deeplink_option.in?(%w[open_both open_checkout_url_only])
    end

    # override
    def default_payout_profile
      Spree::PayoutProfiles::PaywayV2.default
    end

    # override
    def payment_source_class
      Spree::VpagoPaymentSource
    end

    # override
    def support_payout?
      preferred_payment_option.in?(%w[abapay_khqr abapay_khqr_deeplink google_pay])
    end

    # override
    def support_pre_auth? = true

    # override
    def enable_payout?
      default_payout_profile.present? && default_payout_profile.receivable?
    end

    # override
    def enable_pre_auth?
      self[:enable_pre_auth]
    end

    # override
    # authorize payment if pre-auth is enabled, otherwise purchase / complete immediately.
    def auto_capture?
      !enable_pre_auth?
    end

    # override
    # authorize is used when pre auth enabled
    def authorize(_amount, _source, gateway_options = {})
      _, payment_number = gateway_options[:order_id].split('-')
      payment = Spree::Payment.find_by(number: payment_number)

      checker = settle_transaction(payment)

      params = { check: { response: checker.json_response } }

      if checker.success?
        ActiveMerchant::Billing::Response.new(true, 'Payway Gateway: Authorized', params)
      else
        ActiveMerchant::Billing::Response.new(false, 'Payway Gateway: Authorization Failed', params)
      end
    end

    # override
    # purchase is used when pre auth disabled
    def purchase(_amount, _source, gateway_options = {})
      _, payment_number = gateway_options[:order_id].split('-')
      payment = Spree::Payment.find_by(number: payment_number)

      checker = settle_transaction(payment)

      success = checker.success?
      params = {}

      success, params[:payout] = confirm_payouts(payment) if success && payout_total_from_response(payment).present?

      if success
        ActiveMerchant::Billing::Response.new(true, 'Payway Gateway: Purchased', params)
      else
        ActiveMerchant::Billing::Response.new(false, 'Payway Gateway: Purchasing Failed', params)
      end
    end

    # override
    def capture(_amount, _response_code, gateway_options)
      _, payment_number = gateway_options[:order_id].split('-')
      payment = Spree::Payment.find_by(number: payment_number)

      success = true
      params = {}

      success, params[:pre_auth] = complete_pre_auth(payment) if enable_pre_auth?
      success, params[:payout] = confirm_payouts(payment) if success && payout_total_from_response(payment).present?

      if success
        ActiveMerchant::Billing::Response.new(true, 'Payway Gateway: Captured', params)
      else
        ActiveMerchant::Billing::Response.new(false, 'Payway Gateway: Capture Failed', params)
      end
    end

    # override
    def void(_response_code, gateway_options)
      _, payment_number = gateway_options[:order_id].split('-')
      payment = Spree::Payment.find_by(number: payment_number)

      if enable_pre_auth?
        params = {}
        success, params[:pre_auth] = cancel_pre_auth(payment)

        if success
          ActiveMerchant::Billing::Response.new(true, 'Payway Gateway: Pre-authorization successfully canceled.', params)
        else
          ActiveMerchant::Billing::Response.new(false, 'Payway Gateway: Failed to cancel pre-authorization.', params)
        end
      else
        ActiveMerchant::Billing::Response.new(true, 'Payway Gateway: Payment has been voided.')
      end
    end

    # override
    def cancel(_response_code, _payment)
      ActiveMerchant::Billing::Response.new(true, 'Payway Gateway: Payment has been canceled.')
    end

    # Payment#sync_capture!: completes the payment only when ABA reports it captured for the full amount. Always the v2
    # checker, unlike #check_transaction: v1's status 0 covers both held and captured.
    def sync_capture(payment)
      checker = Vpago::PaywayV2::TransactionStatusV2.new(payment).tap(&:call)
      params = { check_transaction: checker.json_response }

      unless checker.captured_in_full?
        reported = [checker.payment_status || checker.error_message, checker.total_amount].compact.join(' ')
        return ActiveMerchant::Billing::Response.new(false, "Payway Gateway: Not Captured in Full at ABA (#{reported}, expected #{checker.amount})", params)
      end

      success = true
      success, params[:payout] = confirm_payouts(payment) if payout_total_from_response(payment).present?

      if success
        ActiveMerchant::Billing::Response.new(true, 'Payway Gateway: Captured at ABA', params)
      else
        ActiveMerchant::Billing::Response.new(false, 'Payway Gateway: Capture Failed', params)
      end
    end

    def check_transaction(payment)
      # ABA requires the use of the v2 API, but it does not yet support payout responses.
      # Until v2 fully supports payouts, we fall back to v1 when payouts are enabled.
      # Otherwise, we use v2 by default.
      checker = if payment.preload_payout_ids.any?
                  Vpago::PaywayV2::TransactionStatus.new(payment)
                else
                  Vpago::PaywayV2::TransactionStatusV2.new(payment)
                end
      checker.call
      checker
    end

    # override: the user's saved ABA accounts or cards this method can charge for the order.
    def reusable_sources(order)
      # Only in the currency items were linked in, the only one they can pay.
      return [] if order.user.blank? || !credentials_on_file? || credentials_currency != order.currency

      Spree::PaymentSources::PaywayV2.usable.where(user_id: order.user_id, payment_method_id: id).to_a
    end

    private

    def validate_khr_payment_option
      return unless khr_unsupported_payment_option? && supported_currencies.include?('KHR')

      errors.add(:supported_currencies, :khr_not_supported_for_payment_option, payment_option: preferred_payment_option)
    end

    # A saved ABA account or card is charged by us; a checkout-form payment was already paid on
    # ABA's page, so it is only checked.
    def settle_transaction(payment)
      return Vpago::PaymentSources::PaywayV2::Charge.call(payment: payment).value[:checker] if payment.source.try(:saved_payment_source)

      check_transaction(payment).tap { |checker| payment.update(transaction_response: checker.json_response) }
    end

    def cancel_pre_auth(payment)
      canceler = Vpago::PaywayV2::PreAuthCanceler.new(payment)
      canceler.call

      data = { request: canceler.request_data, response: canceler.json_response }
      [canceler.success?, data]
    end

    def complete_pre_auth(payment)
      completer = Vpago::PaywayV2::PreAuthCompleter.new(payment)
      completer.call

      data = { request: completer.request_data, response: completer.json_response }
      [completer.success?, data]
    end

    def confirm_payouts(payment)
      expect_payout_total = payment.payouts.sum(:amount)
      payout_total = payout_total_from_response(payment)

      confirmed = false

      if payout_total == expect_payout_total
        payment.payouts.find_each { |payout| payout.update!(state: :confirmed) }
        confirmed = true
      end

      payout_params = { payout_total: payout_total, expect_payout_total: expect_payout_total }
      [confirmed, payout_params]
    end

    def payout_total_from_response(payment)
      payouts_response = payment.transaction_response&.dig('payout')

      return nil if payouts_response.nil? || !payouts_response.is_a?(Array) || payouts_response.empty?

      payouts_response.map { |payout| payout['amt'].to_f }.sum
    end
  end
end
