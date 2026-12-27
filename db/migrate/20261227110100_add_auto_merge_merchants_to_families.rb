class AddAutoMergeMerchantsToFamilies < ActiveRecord::Migration[8.1]
  def change
    add_column :families, :auto_merge_merchants, :boolean, default: true, null: false
  end
end
