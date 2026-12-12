class Spree::VpagoPaymentSource < Spree::Base
  # deprecated preferences from older versions kept for data integrity
  preference :wing_response, :hash
  preference :acleda_response, :hash
  preference :payway_v2_response, :hash

  belongs_to :payment_method
  belongs_to :user, class_name: 'Spree::User'
  belongs_to :updated_by_user, class_name: 'Spree::User'

  # A linked ABA account or card this payment charges through PayWay Credentials on File,
  # instead of the checkout form.
  belongs_to :saved_payment_source, class_name: 'Spree::PaymentSources::PaywayV2', optional: true

  has_one :payment, as: :source

  # validates :updated_reason, presence: true, on: :update

  # Define possible available actions for vpago payments.
  # Then Spree::Payment#actions will select only those where can_<action>? returns true.
  #
  # These actions are triggered via: payment.send("#{action}!")
  # - [void] can be triggered void_transaction (the alias by spree is to avoid conflict with the transition method name)
  # - [open_checkout] is a view action and is handled manually in gems/spree_vpago/app/overrides/spree/admin/payments/_list/actions.html.erb.deface
  # - [process] [capture] [void] [cancel] are built-in methods in the Spree::Payment model.
  #
  # Usages:
  # See fire request method in gems/spree_backend/app/controllers/spree/admin/payments_controller.rb
  # See jobs in gems/spree_vpago/app/jobs/vpago which are triggered by processor jobs.
  #
  # override
  def actions
    %w[open_checkout process capture sync_capture void cancel]
  end

  def can_open_checkout?(payment)
    payment.checkout?
  end

  def can_process?(payment)
    return false if payment.completed? || payment.pending?

    payment.processing? || payment.checkout? || payment.send(:has_invalid_state?)
  end

  # The flow is as follows: payment authorized -> order completed -> capture the amount -> end.
  def can_capture?(payment)
    # Capture action should be triggered when the payment's work (the order, a reschedule…) allows it, which is
    # normally once it's completed/secured for the user (see Vpago::PaymentAdapters::Base#can_capture?).
    return false unless payment.payment_adapter.can_capture?

    # Most likely the payment is already captured, so we don't need to capture it again.
    return false if payment.completed?

    payment.pending?
  end

  # The flow is as follows: our capture failed -> ops captured the pre-auth in the ABA portal -> sync capture -> end.
  # Capture would call ABA's completion again and fail on the already-captured hold; this only reads ABA's status.
  # `failed` too: a pre-auth whose capture failed before captures stopped failing the payment is left there, and
  # only this action can still complete it, since it completes nothing unless ABA confirms the full capture.
  # Allowed whenever capture is (the adapter's can_capture?): an adapter that starts its work when the payment
  # completes lets ops capture before the work, and this is then the only way to complete that payment.
  def can_sync_capture?(payment)
    return false unless payment.payment_adapter.can_capture? && payment.payment_method.enable_pre_auth?

    payment.pending? || payment.processing? || payment.failed?
  end

  # Spree has different refund logic, called credit. We use cancel as refund for now, but only for Vattanac/True Money.
  # In the future, we can adopt Spree's credit logic instead of cancel if needed.
  #
  # The flow is as follows: payment paid -> order fails -> cancel (refund) -> end.
  def can_cancel?(payment)
    return false unless payment.vattanac_mini_app_payment? || payment.true_money_payment?

    # Cancel action is triggered when the payment's work fails to complete.
    # So if it somehow completes, we do not need to cancel the payment.
    return false if payment.payment_adapter.completed?

    # Most likely the payment is already canceled/voided, so we don't need to cancel it again.
    return false if payment.void?

    payment.completed?
  end

  # The flow is as follows: payment authorized -> order failed -> void (release held payment) -> end.
  def can_void?(payment)
    payment.pending?
  end
end
