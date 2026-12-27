class IndexMerchantsOnWebsiteDomain < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :merchants, :website_domain, algorithm: :concurrently
  end
end
