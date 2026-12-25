module Vpago
  module OrderDecorator # rubocop:disable Metrics/ModuleLength
    extend Spree::DisplayMoney

    money_methods :order_adjustment_total, :shipping_discount

    def self.prepended(base)
      base.has_many :payouts, class_name: 'Spree::Payout', through: :payments
      base.has_many :vendor_payment_methods, -> { where(spree_payment_methods: { deleted_at: nil }).reorder(nil).distinct },
                    class_name: 'Spree::PaymentMethod',
                    through: :line_items

      base.state_machine.before_transition from: :cart, do: :ensure_valid_vendor_payment_methods
      base.state_machine.after_transition to: :complete, do: :generate_line_items_total_metadata

      base.delegate :processing_url, :success_url, :process_order_url, to: :order_url_constructor
    end

    # For orders where order_total_after_store_credit is zero (see Vpago::OrderProcessor) --
    # no Spree::Payment is involved, so this mirrors Vpago::PaymentDecorator#user_informer /
    # #url_constructor but keyed on the order directly instead of a payment.
    def user_informer
      @user_informer ||= ::Vpago::PaymentAdapters::Order.for_order(self).user_informer
    end

    def order_url_constructor
      @order_url_constructor ||= Vpago::OrderUrlConstructor.new(self)
    end

    # Extension hook: work a host app still runs in the background after the order completed, which the
    # processing page waits for before redirecting to success. Returns the keys of the steps still
    # pending, in the order the page shows them; extensions append with `super + [...]`. Each step's
    # job reports its own result with UserInformers::Firebase#notify_step.
    def pending_completion_steps
      []
    end

    # override
    def process_payments!
      super

      # Prevent from reaching :complete state if payment is insufficient
      return unless insufficient_processed_payment?

      errors.add(:base, Spree.t(:insufficient_payment_amount_to_cover_the_total))
      false
    end

    def insufficient_processed_payment?
      processed_payment_total < total
    end

    def processed_payment_total
      payment_total + pending_payments.sum(:amount)
    end

    def ensure_valid_vendor_payment_methods
      return if line_items_from_same_vendor?
      return unless vendor_payment_methods.any?

      errors.add(:line_items, 'some_payment_methods_cant_be_used_across_vendors')

      false
    end

    def line_items_from_same_vendor?
      line_items.joins(:variant).pluck('spree_variants.vendor_id').uniq.size == 1
    end

    def required_payway_payout?
      line_items.any?(&:required_payway_payout?) || shipments.any?(&:required_payway_payout?)
    end

    # override
    def available_payment_methods(store = nil)
      @available_payment_methods ||= begin
        payment_methods = if respond_to?(:tenant) && tenant.present?
                            tenant_payment_methods
                          elsif vendor_payment_methods.any?
                            vendor_payment_methods
                          else
                            store ||= self.store
                            store.payment_methods
                          end

        payment_methods = if early_adopter?
                            payment_methods.available_on_frontend_for_early_adopter.select { |pm| pm.available_for_order?(self) }
                          elsif ticket_seller?
                            payment_methods.available_on_back_end.select { |pm| pm.available_for_order?(self) }
                          else
                            payment_methods.available_on_front_end.select { |pm| pm.available_for_order?(self) }
                          end

        payment_methods = Vpago::PaymentMethods::FilterByCurrency.new(payment_methods: payment_methods, currency: currency).execute
        if required_payway_payout?
          payment_methods = if payway_payout_profiles_support_currency?(currency)
                              payment_methods.select do |pm|
                                pm.support_payout? && (pm.default_payout_profile.nil? || pm.default_payout_profile.supports_currency?(currency))
                              end
                            else
                              []
                            end
        end
        payment_methods
      end
    end

    def payway_payout_profiles_support_currency?(currency_code = currency)
      line_items_ok = line_items.all? do |line_item|
        !line_item.required_payway_payout? ||
          line_item.required_active_payout_profiles.payway.any? { |profile| profile.supports_currency?(currency_code) }
      end

      shipments_ok = shipments.all? do |shipment|
        !shipment.required_payway_payout? ||
          shipment.selected_shipping_rate.required_active_payout_profiles.payway.any? { |profile| profile.supports_currency?(currency_code) }
      end

      line_items_ok && shipments_ok
    end

    def early_adopter?
      user.present? && user.respond_to?(:early_adopter?) && user.early_adopter?
    end

    def ticket_seller?
      user.present? && user.respond_to?(:has_spree_role?) && user.has_spree_role?('ticket_seller')
    end

    def tenant_payment_methods
      tenant.tenant_payment_methods
    end

    def line_items_count
      line_items.size
    end

    def generate_line_items_total_metadata
      line_items.each(&:update_total_metadata)
    end

    def order_adjustment_total
      adjustments.eligible.sum(:amount)
    end

    # override this method if you want flexibility
    # for example, host per payment method or tenant
    def payment_host
      ENV.fetch('PAYMENT_BASE_URL')
    end
  end
end

Spree::Order.prepend(Vpago::OrderDecorator) if Spree::Order.included_modules.exclude?(Vpago::OrderDecorator)
