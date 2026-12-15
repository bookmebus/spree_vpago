class AddSavedPaymentSourceIdToSpreeVpagoPaymentSources < ActiveRecord::Migration[7.0]
  def change
    # Added one by one: add_reference passes if_not_exists to the column only, so its index and
    # foreign key would fail on a second run.
    add_column :spree_vpago_payment_sources, :saved_payment_source_id, :bigint, if_not_exists: true
    add_index :spree_vpago_payment_sources, :saved_payment_source_id, if_not_exists: true
    add_foreign_key :spree_vpago_payment_sources, :spree_payment_sources, column: :saved_payment_source_id, if_not_exists: true
  end
end
