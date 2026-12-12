module Vpago
  # Removes a user's saved ABA accounts and cards at ABA when they delete their account. Raises
  # while any removal hit a network error, so Sidekiq retries until ABA has answered for each.
  class PaymentSourcesRemoverJob < ::ApplicationUniqueJob
    class RemovalFailed < StandardError; end

    queue_as :default

    sidekiq_options retry: 10 if respond_to?(:sidekiq_options)

    unique :until_executed, on_conflict: :log if respond_to?(:unique)

    def perform(user_id)
      result = Vpago::PaymentSources::RemoveAllForUser.call(user_id: user_id)
      raise RemovalFailed, result.error.to_s unless result.success?
    end
  end
end
