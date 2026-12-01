module Legacy
  module Conceptio
    # Phase 7b — `design/project_palette_item` → `PaletteItem` (recordable).
    #
    # Un item de palette = un recordable rattaché à la Palette du projet (parent =
    # racine de l'outil, bucket = projet), exactement comme PaletteItemsController.
    #
    # Colonnes legacy consommées :
    #   species_name     → PaletteItem.name (nom latin, affiché en italique)
    #   common_name      → PaletteItem.common_name
    #   layer            → PaletteItem.strata (tirets → underscores : ground-cover
    #                      → ground_cover, sub-canopy → sub_canopy)
    #   quantity         → PaletteItem.quantity
    #   unit_price (€)   → PaletteItem.unit_price_cents
    #   harvest_months   → PaletteItem.harvest_months (libellés FR legacy — « Jan »,
    #                      « Fév », « Juillet », « Août »… → numéros de mois 1-12)
    #   harvest_products → PaletteItem.products (tableau JSON → texte « , »)
    #   variety_id       → PaletteItem.external_variety_id = id de la NOUVELLE
    #                      Plant::Variety via LegacyRef("plant_varieties") — Planto
    #                      est importé avant ; non résolu → loggé + réparé au rejeu
    #                      (enrich remplit le champ resté vide).
    #   palette_id       → Palette du projet (via LegacyRef, FK requise)
    #
    # NON MAPPÉES (rapport de PR) :
    #   species_id / variety_name — PaletteItem n'a AUCUNE FK espèce ; le nom latin
    #     et le nom commun dénormalisés suffisent à l'outil (pas de log unresolved :
    #     rien à réparer, le lien resterait éternellement non résolu) ;
    #   notes (7 lignes non vides) — pas de champ notes sur PaletteItem.
    class PaletteItemImporter < BaseImporter
      # Libellés de mois FR observés au snapshot (abréviations Notion + formes
      # longues, défensif). Libellé inconnu → ignoré (aucun cas au snapshot).
      MONTHS = {
        "jan" => 1, "janvier" => 1,
        "fév" => 2, "fev" => 2, "février" => 2, "fevrier" => 2,
        "mar" => 3, "mars" => 3,
        "avr" => 4, "avril" => 4,
        "mai" => 5,
        "juin" => 6,
        "juil" => 7, "juillet" => 7,
        "août" => 8, "aout" => 8,
        "sep" => 9, "sept" => 9, "septembre" => 9,
        "oct" => 10, "octobre" => 10,
        "nov" => 11, "novembre" => 11,
        "déc" => 12, "dec" => 12, "décembre" => 12
      }.freeze

      def legacy_table = "design_project_palette_items"
      def target_class = PaletteItem

      private

      # Enrichissables au rejeu — `.presence`/`.compact` garantissent qu'un rejeu
      # sans nouveauté reste « inchangé » (pas d'enrich spurious sur un tableau vide).
      def attributes(row)
        {
          name: row[:species_name].presence,
          common_name: row[:common_name].presence,
          external_variety_id: resolve_variety_id(row),
          harvest_months: months(row).presence,
          products: products(row)
        }.compact
      end

      def build_record(attrs, row)
        palette = resolve!(row, fk_column: "palette_id", legacy_table: "design_project_palettes", legacy_id: row[:palette_id])
        return nil unless palette

        recording = palette.recording
        Recording.compose!(
          bucket: recording.bucket, creator: creator, parent: recording,
          recordable: PaletteItem.new(
            name: row[:species_name], common_name: row[:common_name].presence,
            strata: strata(row), quantity: row[:quantity].presence || 1,
            unit_price_cents: to_cents(row[:unit_price]),
            external_variety_id: attrs[:external_variety_id],
            harvest_months: months(row), products: products(row),
            **timestamp_attributes(row)
          ),
          title: row[:species_name]
        ).recordable
      end

      # variety_id legacy → id (chaîne) de la nouvelle Plant::Variety. Absent → nil
      # (aucun log) ; pas encore importée → nil + LegacyUnresolvedRef (healing).
      def resolve_variety_id(row)
        variety = resolve!(row, fk_column: "variety_id", legacy_table: "plant_varieties", legacy_id: row[:variety_id])
        variety&.id&.to_s
      end

      def strata(row) = row[:layer].to_s.tr("-", "_")
      def to_cents(price) = (price.to_f * 100).round
      def months(row) = json_array(row[:harvest_months]).filter_map { |l| MONTHS[l.to_s.strip.downcase] }.uniq.sort
      def products(row) = json_array(row[:harvest_products]).map(&:to_s).reject(&:blank?).join(", ").presence

      # jsonb : déjà désérialisé par l'adaptateur en extraction réelle, chaîne JSON
      # ou tableau Ruby selon la source — on accepte les deux (défensif).
      def json_array(value)
        value.is_a?(String) ? Array(JSON.parse(value)) : Array(value)
      rescue JSON::ParserError
        []
      end
    end
  end
end
