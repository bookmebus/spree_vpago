# Put :payment_processing at a higher priority in your project: config/sidekiq.yml
module Vpago
  module PaymentSources
    # Runs the gateway's activation for a link/renew callback. ABA can call back a moment before
    # Get token details reports the token, so "not issued yet" and network errors are retried
    # briefly; the app's `confirm` covers anything that still slips through.
    #
    # Not a unique job: activejob-uniqueness keeps its lock through a failed perform, so retry_on's
    # re-enqueue would be dropped. Two runs for one attempt are safe: the unique
    # (type, gateway_payment_profile_id) index lets only one of them save the item.
    class ActivateJob < ::ApplicationJob
      class NotActivatedYet < StandardError; end

      queue_as :payment_processing

      # The block ends it after these attempts: without one ActiveJob re-raises, and Sidekiq would
      # retry on its own schedule (25 times over ~3 weeks), asking ABA each time.
      retry_on NotActivatedYet, wait: 10.seconds, attempts: 5 do |job, error|
        VpagoLogger.error(
          label: 'Vpago::PaymentSources::ActivateJob gave up',
          data: { request_id: job.arguments.first.to_h.with_indifferent_access.dig(:attempt, :request_id), error_message: error.message }
        )
      end

      def perform(options = {})
        attempt = options[:attempt].to_h.symbolize_keys
        payment_method = Spree::PaymentMethod.find_by(id: attempt[:payment_method_id])
        return unless payment_method&.support_payment_sources?

        result = payment_method.activate_payment_source(attempt)
        raise NotActivatedYet, result.error.to_s if Vpago::PaymentSources.pending?(result)
      end
    end
  end
end
