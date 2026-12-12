module Spree
  class Gateway::PaywayV2 < PaymentMethod
    ABAPAY_KHQR_DEEPLINK_OPTIONS = %w[open_both open_deeplink_only open_checkout_url_only].freeze
    PAYMENT_OPTIONS = %w[abapay_khqr_deeplink abapay_khqr cards wechat alipay google_pay].freeze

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
    CREDENTIALS_ON_FILE_KINDS = %w[account card].freeze
    preference :credentials_on_file_kind, :string
    # PayWay's transaction context: one flag for saving an item, another for paying with it
    # (the purchase-with-token API rejects the linking flags).
    # No preference defaults, so the admin form stays empty on methods that don't link anything;
    # the readers below fall back to these values when a linking method leaves them blank.
    preference :credentials_token_flag, :string
    preference :credentials_payment_token_flag, :string
    preference :credentials_currency, :string
    DEFAULT_CREDENTIALS_TOKEN_FLAG = 'CITI_FLEX'.freeze
    DEFAULT_CREDENTIALS_PAYMENT_TOKEN_FLAG = 'CITU_FLEX'.freeze
    DEFAULT_CREDENTIALS_CURRENCY = 'USD'.freeze

    # For reviewing purpose, not used in actual flow
    preference :reviewing_mode, :boolean, default: false

    validates :preferred_public_key, presence: true, if: :enable_pre_auth?
    validates :preferred_abapay_khqr_deeplink_option, inclusion: { in: ABAPAY_KHQR_DEEPLINK_OPTIONS }, if: :abapay_khqr_deeplink?
    validates :preferred_payment_option, inclusion: { in: PAYMENT_OPTIONS }
    validates :preferred_credentials_on_file_kind, inclusion: { in: CREDENTIALS_ON_FILE_KINDS }, allow_blank: true
    validates :preferred_credentials_currency, inclusion: { in: %w[USD KHR] }, allow_blank: true, if: :credentials_on_file?

    def credentials_on_file?
      preferred_credentials_on_file_kind.present?
    end

    def credentials_token_flag
      preferred_credentials_token_flag.presence || DEFAULT_CREDENTIALS_TOKEN_FLAG
    end

    def credentials_payment_token_flag
      preferred_credentials_payment_token_flag.presence || DEFAULT_CREDENTIALS_PAYMENT_TOKEN_FLAG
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

      return saved_payment_source_unusable_response if saved_payment_source_unusable?(payment)

      charge = charge_saved_payment_source(payment)
      checker = check_transaction(payment)
      payment.update(transaction_response: checker.json_response)
      retry_unless_saved_charge_settled!(payment, checker, charge)
      saved_payment_source(payment)&.extend_expiry_after_payment! if charge && checker.success?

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

      return saved_payment_source_unusable_response if saved_payment_source_unusable?(payment)

      charge = charge_saved_payment_source(payment)
      checker = check_transaction(payment)
      payment.update(transaction_response: checker.json_response)
      retry_unless_saved_charge_settled!(payment, checker, charge)
      saved_payment_source(payment)&.extend_expiry_after_payment! if charge && checker.success?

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
      return [] if order.user.blank? || !credentials_on_file?

      Vpago::PaymentSources::UsableForOrder.new(user: order.user, order: order).call.where(payment_method_id: id).to_a
    end

    private

    def saved_payment_source(payment)
      payment.source.try(:saved_payment_source)
    end

    # Removed or expired since the customer picked it: nothing is sent to ABA.
    def saved_payment_source_unusable?(payment)
      saved = saved_payment_source(payment)
      saved.present? && !saved.usable?
    end

    def saved_payment_source_unusable_response
      ActiveMerchant::Billing::Response.new(false, 'Payway Gateway: Saved payment method is no longer available', {})
    end

    # Sends the charge for a payment that uses a saved item; nil for a checkout-form payment,
    # whose customer already paid on ABA's page. Sent on every attempt: ABA rejects a repeated
    # tran_id, so a retry after a lost response can't charge twice, and check-transaction below
    # decides the outcome either way.
    #
    # Returns the client, or :unknown when the request may or may not have reached ABA.
    def charge_saved_payment_source(payment)
      saved = saved_payment_source(payment)
      return if saved.nil?

      charge = Vpago::PaywayV2::Credentials::Purchase.new(payment, saved).call
      log_saved_charge(payment, saved, success: charge.success?, status: charge.json_response['status'])
      charge
    rescue Faraday::Error => e
      log_saved_charge(payment, saved, error_class: e.class.name, error_message: e.message)
      :unknown
    end

    # A saved-item charge has no customer waiting on ABA's page to finish it, so a result that
    # isn't final yet is retried (ConnectionError -> PaymentProcessor -> Sidekiq retry) instead of
    # failing the payment:
    # - PENDING at ABA;
    # - "not found" after a charge whose response was lost, which a retry re-sends.
    # "Not found" after ABA answered the charge means ABA refused it, so the payment fails.
    def retry_unless_saved_charge_settled!(payment, checker, charge)
      return if charge.nil? || checker.success?

      pending = checker.try(:pending?) || (charge == :unknown && checker.try(:status_code) == '6')
      return unless pending

      raise ActiveMerchant::ConnectionError.new("Payway Gateway: saved payment method charge for #{payment.number} not settled yet", nil)
    end

    def log_saved_charge(payment, saved, **result)
      VpagoLogger.log(
        label: 'Spree::Gateway::PaywayV2#charge_saved_payment_source',
        data: { payment_number: payment.number, saved_payment_source_id: saved.id, kind: saved.kind, masked_number: saved.masked_number, **result }
      )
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
