module Spree
  module Api
    module V2
      module Storefront
        module Account
          # The signed-in user's saved accounts and cards, of every gateway that offers them. Each
          # action dispatches through the item's (or the link choice's) payment method, which runs
          # its gateway's services (see Spree::PaymentMethod#support_payment_sources?).
          # Linking and renewing are two steps: `create`/`renew` return { kind, link_token, link_url }
          # and the app opens link_url, the gateway's own page; `confirm` with the link_token then
          # finishes it once the customer approved.
          class PaymentSourcesController < ::Spree::Api::V2::ResourceController
            before_action :require_spree_current_user
            before_action :load_payment_source, only: %i[update destroy renew]

            # override
            # GET: the user's items, default first, with `meta.link_options` for the "Link" choices.
            # GET ?order_token=: only the items usable to pay that order.
            def index
              if params[:order_token].present?
                sources = sources_for_order
                meta = {}
              else
                sources = collection.includes(:payment_method).order(is_default: :desc, created_at: :desc).to_a
                meta = { link_options: link_options }
              end

              # A user has a handful of items, so unpaginated (Spree's serialize_collection expects pages).
              render_serialized_payload { resource_serializer.new(sources, params: serializer_params, include: resource_includes, fields: sparse_fields, meta: meta).serializable_hash }
            end

            # POST { kind: a link option's kind, platform: web|android|ios }
            def create
              payment_method = link_payment_methods.detect { |method| method.payment_source_link_kind == params[:kind].to_s }
              return render_error_payload('payment_method_not_found', 422) if payment_method.nil?

              result = payment_method.start_payment_source_link(user: spree_current_user, platform: params[:platform])
              return render_error_payload(result.error.to_s, 422) unless result.success?

              render json: result.value, status: :created
            end

            # POST { link_token }: 200 with the item once active, 202 while ABA hasn't issued the
            # token yet (the app keeps polling), 422 for an expired or foreign token.
            def confirm
              attempt = Vpago::PaymentSources::LinkToken.decode(params[:link_token])
              return render_error_payload('link_token_expired', 422) unless attempt && attempt[:user_id].to_s == spree_current_user.id.to_s

              payment_method = Spree::PaymentMethod.find_by(id: attempt[:payment_method_id])
              return render_error_payload('link_token_expired', 422) unless payment_method&.active? && payment_method.support_payment_sources?

              result = payment_method.activate_payment_source(attempt)

              if result.success?
                render_serialized_payload { serialize_resource(result.value[:payment_source]) }
              elsif Vpago::PaymentSources.pending?(result)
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
              result = @payment_source.payment_method.remove_payment_source(@payment_source)
              return render_error_payload(result.error.to_s, 422) unless result.success?

              head :no_content
            end

            # POST { platform: web|android|ios }
            def renew
              return render_error_payload('not_renewable', 422) unless @payment_source.renewable?

              result = @payment_source.payment_method.renew_payment_source(@payment_source, platform: params[:platform])
              return render_error_payload(result.error.to_s, 422) unless result.success?

              render json: result.value, status: :ok
            end

            private

            # override
            def collection
              Spree::PaymentSource.linked.where(user: spree_current_user)
            end

            # The same rule FindOrCreate charges with (Spree's reusable_sources), from each of the
            # order's payment methods, default first.
            def sources_for_order
              order = spree_current_user.orders.find_by!(token: params[:order_token])
              sources = order.available_payment_methods.select(&:support_payment_sources?).flat_map { |method| method.reusable_sources(order) }
              ActiveRecord::Associations::Preloader.new(records: sources, associations: :payment_method).call
              sources.sort_by { |source| [source.is_default ? 0 : 1, -source.created_at.to_f] }
            end

            # The store's active methods that offer a "Link" choice, one per kind (the first wins).
            # Picked in Ruby: the kind is a serialized preference, not a column.
            def link_payment_methods
              @link_payment_methods ||= current_store.payment_methods.active.order(:position, :id)
                                                     .select { |method| method.support_payment_sources? && method.payment_source_link_kind.present? }
                                                     .uniq(&:payment_source_link_kind)
            end

            # One "Link" choice per kind, with that method's name and icon, so admin controls both
            # and a kind without a method isn't offered.
            def link_options
              link_payment_methods.map do |method|
                { kind: method.payment_source_link_kind, name: method.name, icon_name: method.preferences[:icon_name].presence, payment_method_id: method.id }
              end
            end

            def load_payment_source
              @payment_source = collection.find(params[:id])
            end

            # override: an item shows the logo of the payment method it was linked through.
            def default_resource_includes
              %w[payment_method]
            end

            # override
            def model_class
              Spree::PaymentSource
            end

            # override
            def resource_serializer
              Spree::V2::Storefront::PaymentSourceSerializer
            end
          end
        end
      end
    end
  end
end
