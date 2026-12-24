module Vpago
  module PaymentSources
    module PaywayV2
      # PayWay's customer ID (ctid): we generate it, one per user, and send it with every link
      # request, so all of a user's linked accounts and cards sit under the same customer at ABA.
      # Kept in the user's private_metadata, which both Spree::User and Spree::LegacyUser have.
      class FindOrCreateCtid
        prepend Spree::ServiceModule::Base

        METADATA_KEY = 'payway_ctid'.freeze
        PREFIX = 'BMP'.freeze
        RANDOM_LENGTH = 16 # PayWay allows 5–24 letters and digits

        # Read only: for checking a token ABA reports against the user it was linked for.
        def self.stored_ctid(user)
          (user.private_metadata || {})[METADATA_KEY].presence
        end

        def call(user:)
          ctid = self.class.stored_ctid(user)
          return success(ctid: ctid) if ctid.present?

          # Locked so two link requests at once can't each store a different ctid.
          user.with_lock do
            ctid = self.class.stored_ctid(user.reload) || generate_ctid
            user.update_column(:private_metadata, (user.private_metadata || {}).merge(METADATA_KEY => ctid))
          end

          success(ctid: ctid)
        end

        private

        def generate_ctid
          "#{PREFIX}#{SecureRandom.alphanumeric(RANDOM_LENGTH)}"
        end
      end
    end
  end
end
