# Put :payment_processing at a higher priority in your project: config/sidekiq.yml
module Vpago
  # Runs Activate for a link/renew callback. ABA can call back a moment before Get token details
  # reports the token, so "not issued yet" and network errors are retried briefly; the app's
  # `confirm` covers anything that still slips through.
  class PaymentSourceActivatorJob < ::ApplicationUniqueJob
    class NotActivatedYet < StandardError; end

    RETRYABLE_ERRORS = [Vpago::PaymentSources::Activate::TOKEN_NOT_ISSUED, Vpago::PaymentSources::Activate::CONNECTION_FAILED].freeze

    queue_as :payment_processing

    retry_on NotActivatedYet, wait: 10.seconds, attempts: 5

    # Keyed on the attempt, so ABA calling back twice doesn't run it twice at once.
    unique :until_executed, lock_ttl: 10.minutes, on_conflict: :log if respond_to?(:unique)

    def perform(attempt)
      result = Vpago::PaymentSources::Activate.call(attempt: attempt)
      return if result.success?

      raise NotActivatedYet, result.error.to_s if RETRYABLE_ERRORS.include?(result.error.value)
    end
  end
end
