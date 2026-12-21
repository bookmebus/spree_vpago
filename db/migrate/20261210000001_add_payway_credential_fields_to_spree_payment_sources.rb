class AddPaywayCredentialFieldsToSpreePaymentSources < ActiveRecord::Migration[7.0]
  def change
    add_column :spree_payment_sources, :kind, :string, if_not_exists: true
    add_column :spree_payment_sources, :state, :string, default: 'active', null: false, if_not_exists: true
    add_column :spree_payment_sources, :is_default, :boolean, default: false, null: false, if_not_exists: true
    add_column :spree_payment_sources, :expires_at, :datetime, if_not_exists: true

    add_index :spree_payment_sources, %i[user_id type state], if_not_exists: true
  end
end
