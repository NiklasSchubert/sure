class CreateWebsiteLogos < ActiveRecord::Migration[8.1]
  def change
    create_table :website_logos, id: :uuid do |t|
      t.string :domain, null: false, index: { unique: true }
      t.string :version
      t.datetime :checked_at

      t.timestamps
    end

    add_column :merchants, :website_domain, :string
  end
end
