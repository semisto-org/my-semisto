module Legacy
  module Academy
    # Phase 6b.4 — `academy/idea_note` → `IdeaNote` (backlog d'idées d'activités,
    # référentiel hub-scopé, PAS un recordable — patron TrainingTypeImporter).
    # Hérite directement de Legacy::Importer : idempotence LegacyRef + fusion par
    # titre dans le hub, timestamps legacy préservés à la création.
    #
    # Colonnes legacy consommées :
    #   academy_idea_notes.title    → IdeaNote.title
    #   academy_idea_notes.content  → content (texte brut, verbatim)
    #   academy_idea_notes.category → category (subject/other, verbatim)
    #   academy_idea_notes.tags     → tags (jsonb ; setter tolérant du modèle)
    # NON REPRIS (scories Notion, décision modèle IdeaNote / ISC-217) :
    #   notion_id, notion_created_at, notion_updated_at.
    class IdeaNoteImporter < Legacy::Importer
      def initialize(hub:)
        @hub = hub
        super()
      end

      def legacy_table = "academy_idea_notes"
      def target_class = IdeaNote

      private

      attr_reader :hub

      def attributes(row)
        {
          hub: hub,
          title: row[:title].presence,
          content: row[:content].presence,
          category: row[:category].presence,
          tags: tags_list(row[:tags])
        }.compact
      end

      # Fusion par titre dans le hub (idempotence au-delà de LegacyRef : rejeu sûr
      # même si la prod vivante contient déjà l'idée). Casse-insensible.
      def match_existing(row)
        return nil if row[:title].blank?
        IdeaNote.where(hub_id: hub.id).where("LOWER(title) = ?", row[:title].to_s.downcase).first
      end

      # tags legacy = jsonb : déjà casté en Array par l'adaptateur, ou chaîne JSON
      # selon le chemin — normalisé en tableau de chaînes propres. On n'appelle
      # JAMAIS split(",") sur du JSON (piège du setter générique du modèle).
      def tags_list(raw)
        list = raw.is_a?(String) ? parse_json_array(raw) : raw
        Array(list).map { |t| t.to_s.strip }.reject(&:blank?)
      end

      def parse_json_array(str)
        JSON.parse(str)
      rescue JSON::ParserError
        str.split(",")
      end
    end
  end
end
