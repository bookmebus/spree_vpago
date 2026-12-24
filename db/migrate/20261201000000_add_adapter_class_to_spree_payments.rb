class AddAdapterClassToSpreePayments < ActiveRecord::Migration[7.0]
  def change
    add_column :spree_payments, :adapter_class, :string, if_not_exists: true
  end
end
