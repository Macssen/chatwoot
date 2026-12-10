# MercadoLibre sellers now authorize the installation's own app (super admin config) instead of an app per account.
class UsePlatformMercadolibreApp < ActiveRecord::Migration[7.1]
  def change
    remove_reference :mercadolibre_sellers, :mercadolibre_app, null: false, foreign_key: true, index: true

    drop_table :mercadolibre_apps do |t|
      t.integer :account_id, null: false
      t.bigint :app_id, null: false
      t.string :app_secret, null: false
      t.timestamps
      t.index :account_id, unique: true
      t.index :app_id, unique: true
    end
  end
end
