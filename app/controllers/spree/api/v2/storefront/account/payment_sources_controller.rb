module Spree
  module Api
    module V2
      module Storefront
        module Account
          # The signed-in user's saved ABA accounts and cards (PayWay Credentials on File).
          # Linking and renewing are two steps: `create`/`renew` start it at ABA and return a
          # link_token, then `confirm` with that token finishes it once the customer approved.
          class PaymentSourcesController < ::Spree::Api::V2::ResourceController
            before_action :require_spree_current_user
            before_action :load_payment_source, only: %i[update destroy renew]

            # GET: the user's items, default first, with `meta.link_options` for the "Link" choices.
            # GET ?order_token=: only the items usable to pay that order.
            def index
              if params[:order_token].present?
                order = spree_current_user.orders.find_by!(token: params[:order_token])
                sources = Vpago::PaymentSources::UsableForOrder.new(user: spree_current_user, order: order).call
                meta = {}
              else
                sources = Spree::PaymentSources::PaywayV2.linked.where(user_id: spree_current_user.id)
                meta = { link_options: Vpago::PaymentSources::StartLink.link_options(store: current_store) }
              end

              # A user has a handful of items, so unpaginated (Spree's serialize_collection expects pages).
              sources = sources.includes(:payment_method).order(default: :desc, created_at: :desc)
              render_serialized_payload { resource_serializer.new(sources.to_a, params: serializer_params, meta: meta).serializable_hash }
            end

            # POST { kind: account|card, platform: web|android|ios }
            def create
              result = Vpago::PaymentSources::StartLink.call(user: spree_current_user, kind: params[:kind].to_s, store: current_store, platform: params[:platform])
              return render_error_payload(result.error.to_s, 422) unless result.success?

              render json: result.value, status: :created
            end

            # POST { link_token }: 200 with the item once active, 202 while ABA hasn't issued the
            # token yet (the app keeps polling), 422 for an expired or foreign token.
            def confirm
              attempt = Vpago::PaymentSources::LinkToken.decode(params[:link_token])
              return render_error_payload('link_token_expired', 422) if attempt.nil? || attempt[:user_id].to_s != spree_current_user.id.to_s

              result = Vpago::PaymentSources::Activate.call(attempt: attempt)
              return render_serialized_payload { serialize_resource(result.value[:payment_source]) } if result.success?

              if pending?(result)
                render json: { status: :pending }, status: :accepted
              else
                render_error_payload(result.error.to_s, 422)
              end
            end

            # PATCH { default: true }
            def update
              return render_error_payload('only_default_can_be_set', 422) unless ActiveModel::Type::Boolean.new.cast(params[:default])

              result = Vpago::PaymentSources::SetDefault.call(payment_source: @payment_source)
              return render_error_payload(result.error.to_s, 422) unless result.success?

              render_serialized_payload { serialize_resource(@payment_source) }
            end

            def destroy
              result = Vpago::PaymentSources::Remove.call(payment_source: @payment_source)
              return render_error_payload(result.error.to_s, 422) unless result.success?

              head :no_content
            end

            def renew
              result = Vpago::PaymentSources::StartRenew.call(payment_source: @payment_source)
              return render_error_payload(result.error.to_s, 422) unless result.success?

              render json: result.value, status: :ok
            end

            private

            def pending?(result)
              [Vpago::PaymentSources::Activate::TOKEN_NOT_ISSUED, Vpago::PaymentSources::Activate::CONNECTION_FAILED].include?(result.error.value)
            end

            def load_payment_source
              @payment_source = Spree::PaymentSources::PaywayV2.linked.find_by!(id: params[:id], user_id: spree_current_user.id)
            end

            def model_class
              Spree::PaymentSources::PaywayV2
            end

            def collection_serializer
              resource_serializer
            end

            def resource_serializer
              Spree::V2::Storefront::PaymentSourceSerializer
            end
          end
        end
      end
    end
  end
end
