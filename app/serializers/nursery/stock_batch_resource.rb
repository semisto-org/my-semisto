module Nursery
  # Sérialisation API d'un lot de stock. Prix en CENTS. `reserved_quantity` est exposé
  # en LECTURE (utile à la sync pour connaître l'immobilisé) mais refusé en écriture :
  # il appartient à la machine d'états des commandes.
  class StockBatchResource
    include Alba::Resource

    root_key :stock_batch, :stock_batches

    attributes :id, :site_id, :species_id, :variety_id, :container_id,
               :quantity, :available_quantity, :reserved_quantity,
               :price_cents, :price_semos, :accepts_semos,
               :growth_stage, :status, :expected_availability_on, :availability_label,
               :sowing_date, :origin, :notes, :created_at, :updated_at

    attribute :display_name do |batch|
      batch.display_name
    end

    attribute :species_latin_name do |batch|
      batch.species&.latin_name
    end

    attribute :variety_latin_name do |batch|
      batch.variety&.latin_name
    end

    attribute :container_name do |batch|
      batch.container&.display_name
    end

    attribute :site_name do |batch|
      batch.site&.name
    end
  end
end
