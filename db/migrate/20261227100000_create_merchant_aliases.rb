class CreateMerchantAliases < ActiveRecord::Migration[8.1]
  def change
    create_table :merchant_aliases, id: :uuid do |t|
      t.references :family, null: false, foreign_key: { on_delete: :cascade }, type: :uuid, index: false
      t.references :merchant, null: false, foreign_key: { on_delete: :cascade }, type: :uuid
      t.string :name, null: false
      t.string :normalized_name, null: false
      t.string :match_kind, null: false
      t.string :origin, null: false

      t.timestamps
    end

    add_index :merchant_aliases, [ :family_id, :match_kind, :normalized_name ], unique: true
  end
end
