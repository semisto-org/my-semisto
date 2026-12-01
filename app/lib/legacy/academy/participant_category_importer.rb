module Legacy
  module Academy
    # Phase 6b.4 — `academy/participant_category` → `ParticipantCategory` (recordable).
    #
    # La catégorie est un recordable rattaché au `participant_list` du projet
    # academy (parent = racine de l'outil, bucket = projet), exactement comme
    # ParticipantCategoriesController.
    #
    # Colonnes legacy consommées :
    #   academy_participant_categories.label     → ParticipantCategory.label
    #   academy_participant_categories.price     → price_cents (euros → centimes)
    #   academy_participant_categories.max_spots → quota (0 legacy = illimité → nil)
    #   academy_participant_categories.training_id → projet (via LegacyRef)
    # HORS PÉRIMÈTRE : deposit_amount, position (couche Academio, Phase 6b.2).
    class ParticipantCategoryImporter < BaseImporter
      def legacy_table = "academy_participant_categories"
      def target_class = ParticipantCategory

      private

      # Enrichissables au rejeu (fusion des champs vides).
      def attributes(row) = { label: row[:label].presence, price_cents: to_cents(row[:price]) }.compact

      def build_record(_attrs, row)
        project = resolve_project(row, row[:training_id])
        return nil unless project

        list = tool_root(project, "participant_list")
        Recording.compose!(
          bucket: project, creator: creator, parent: list,
          recordable: ParticipantCategory.new(label: row[:label], price_cents: to_cents(row[:price]), quota: quota(row)),
          title: row[:label]
        ).recordable
      end

      def to_cents(price) = (price.to_f * 100).round
      def quota(row) = row[:max_spots].to_i.positive? ? row[:max_spots].to_i : nil
    end
  end
end
