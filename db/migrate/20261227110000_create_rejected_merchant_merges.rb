class CreateRejectedMerchantMerges < ActiveRecord::Migration[8.1]
  def change
    create_table :rejected_merchant_merges, id: :uuid do |t|
      t.references :family, null: false, foreign_key: { on_delete: :cascade }, type: :uuid, index: false
      t.string :name, null: false
      t.string :other_name, null: false

      t.timestamps
    end

    add_index :rejected_merchant_merges, [ :family_id, :name, :other_name ], unique: true
  end
end
