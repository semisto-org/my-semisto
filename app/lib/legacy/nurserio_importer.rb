module Legacy
  # P.1 — importe la pépinière de l'ancienne app → Nurserio, en étrangleur idempotent.
  # Orchestre les sous-importeurs (Legacy::Nurserio::*) dans l'ORDRE DE DÉPENDANCE —
  # chaînage FK EXCLUSIVEMENT via LegacyRef, jamais par clé legacy :
  #
  #   1. nursery_nurseries    → Nursery::Site       ← racine (pépinières / points de retrait)
  #   2. nursery_containers   → Nursery::Container  ← référentiel contenants
  #   3. nursery_stock_batches→ Nursery::StockBatch ← site (requis) + Planto species/variety
  #   4. nursery_orders       → Nursery::Order      ← member par email, pickup_site via LegacyRef
  #   5. nursery_order_lines  → Nursery::OrderLine  ← commande + lot via LegacyRef
  #
  # Import MONO-HUB (patron AdministratioImporter) : tout est rattaché au hub du run.
  # Le catalogue botanique Planto (`legacy:plants`) doit être importé AVANT pour que la
  # résolution des espèces/variétés aboutisse (sinon : lots différés, réparés au rejeu).
  #
  # INVARIANTS hérités de Legacy::Importer (par sous-importeur) : idempotence (rejeu×2 =
  # 0 doublon), enrich (ne remplit que les champs vides), FK cross-domaine via LegacyRef
  # + LegacyUnresolvedRef (healing au rejeu), timestamps legacy à la création,
  # skip-and-log, Report par table.
  class NurserioImporter
    attr_reader :hub, :site_importer, :container_importer, :stock_batch_importer,
                :order_importer, :order_line_importer

    def initialize(hub:)
      @hub = hub
    end

    def run(sites: [], containers: [], stock_batches: [], orders: [], order_lines: [])
      @site_importer        = Nurserio::SiteImporter.new(hub: hub).tap { |i| i.run(sites) }
      @container_importer   = Nurserio::ContainerImporter.new(hub: hub).tap { |i| i.run(containers) }
      @stock_batch_importer = Nurserio::StockBatchImporter.new(hub: hub).tap { |i| i.run(stock_batches) }
      @order_importer       = Nurserio::OrderImporter.new(hub: hub).tap { |i| i.run(orders) }
      @order_line_importer  = Nurserio::OrderLineImporter.new(hub: hub).tap { |i| i.run(order_lines) }

      Rails.logger.info("[Legacy::NurserioImporter] #{summary}")
      summary
    end

    def summary
      {
        sites:         site_importer&.report&.to_h,
        containers:    container_importer&.report&.to_h,
        stock_batches: stock_batch_importer&.report&.to_h,
        orders:        order_importer&.report&.to_h,
        order_lines:   order_line_importer&.report&.to_h,
        diagnostics: {
          species_unresolved: stock_batch_importer&.species_unresolved
        }
      }
    end
  end
end
