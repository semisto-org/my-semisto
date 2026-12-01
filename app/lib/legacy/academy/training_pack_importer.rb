module Legacy
  module Academy
    # Phase 6b.2 — `academy/training_pack` (+ `training_pack_item`) → `TrainingPack`
    # (recordable) + `TrainingPackItem`. Le pack est composé VIA LA SPINE sous la
    # ParticipantList de son activité (comme ParticipantCategory) : d'où l'héritage de
    # BaseImporter (build_record compose au lieu de `.new`). Idempotent (LegacyRef) ;
    # au rejeu, enrich ne remplit que les champs vides + réconcilie les items.
    #
    # Colonnes legacy consommées :
    #   academy_training_packs.training_id → activité (Project) via LegacyRef
    #   academy_training_packs.name        → TrainingPack.name
    #   academy_training_packs.price       → price_cents (× 100)
    #   :items (pré-joint) = [{ participant_category_id:, quantity: }] → TrainingPackItem
    # HORS PÉRIMÈTRE (couche non livrée) : deposit_amount, position.
    #
    # Les items pointent des `participant_category` legacy → résolus via LegacyRef
    # (importés par ParticipantCategoryImporter). FK non résolue → loggée + réparée au
    # rejeu (healing), jamais perdue (ISC-227).
    class TrainingPackImporter < BaseImporter
      def legacy_table = "academy_training_packs"
      def target_class = TrainingPack

      private

      def attributes(row)
        { name: row[:name].presence, price_cents: price_cents(row) }.compact
      end

      def build_record(_attrs, row)
        project = resolve_project(row, row[:training_id])
        return nil unless project

        list = tool_root(project, "participant_list")
        return nil unless list # pas encore de liste → différé, reconstruit au rejeu

        Recording.compose!(
          bucket: project, creator: creator, parent: list,
          recordable: TrainingPack.new(name: row[:name], price_cents: price_cents(row)),
          title: row[:name]
        ).recordable
      end

      # Composition pack↔tarifs : chaque item legacy (participant_category) → TrainingPackItem.
      # Additif et idempotent (find_or_create_by), jamais destructeur (la prod vivante fait foi).
      def after_import_row(pack, row, _ref)
        Array(row[:items]).each do |item|
          category = resolve!(row, fk_column: "participant_category_id",
                              legacy_table: "academy_participant_categories", legacy_id: item[:participant_category_id])
          next unless category

          pack.training_pack_items.find_or_create_by!(participant_category_id: category.id) do |i|
            i.quantity = (item[:quantity] || 1)
          end
        end
      end

      def price_cents(row)
        return 0 if row[:price].blank?
        (row[:price].to_f * 100).round
      end
    end
  end
end
