# Fabriques partagées pour les tests Nurserio (P.1). Construction VIA LES MODÈLES
# (jamais insert_all) — les validations et la machine d'états s'appliquent.
module NurserioTestHelper
  def nursery_hub = hubs(:wallonie)

  def create_species(latin: "Malus domestica", **attrs)
    Plant::Species.create!({ latin_name: latin, plant_type: "tree" }.merge(attrs))
  end

  def create_variety(species:, latin: "Malus domestica 'Reinette'", **attrs)
    Plant::Variety.create!({ latin_name: latin, species: species }.merge(attrs))
  end

  def create_site(hub: nursery_hub, name: "Pépinière des 4 Sources", **attrs)
    Nursery::Site.create!({ hub: hub, name: name, contact_email: "pepiniere@example.com" }.merge(attrs))
  end

  def create_container(hub: nursery_hub, name: "Godet 9", short_name: "G9", **attrs)
    Nursery::Container.create!({ hub: hub, name: name, short_name: short_name }.merge(attrs))
  end

  def create_batch(hub: nursery_hub, site: nil, species: nil, available: 10, price_euros: "12.50", **attrs)
    site ||= create_site(hub: hub)
    species ||= create_species(latin: "Sp #{SecureRandom.hex(3)}")
    Nursery::StockBatch.create!({
      site: site, species: species, quantity: available, available_quantity: available,
      reserved_quantity: 0, price_euros: price_euros, status: "available"
    }.merge(attrs))
  end

  def create_order(hub: nursery_hub, site: nil, email: "alice@example.com", **attrs)
    Nursery::Order.create!({ hub: hub, pickup_site: site, customer_name: "Alice", customer_email: email }.merge(attrs))
  end

  # Ajoute une ligne (prix hérité du lot) et recalcule les totaux de la commande.
  def add_line(order, batch, quantity: 1, unit_price_euros: nil)
    line = order.order_lines.new(stock_batch: batch, quantity: quantity)
    line.unit_price_euros = unit_price_euros if unit_price_euros
    line.save!
    order.recalculate!
    line
  end
end
