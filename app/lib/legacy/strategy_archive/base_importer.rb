module Legacy
  module StrategyArchive
    # Stratégie (Q4 2026-07-06, archive aplatie) — base commune : chaque
    # sous-importeur produit UN Document par ligne parente, composé dans le
    # dossier de sa famille (parent), corps HTML aplatissant les champs et les
    # tables enfants. FIDÉLITÉ TEXTE, pas de reconstruction d'outil : le dump
    # 2026-07-06 reste la source d'une éventuelle reprise structurée (future
    # app Gouvernance).
    #
    # Les NOMS de membres (auteurs, décideurs, votants) sont résolus à la
    # création via LegacyRef("members") → Member#name, sinon consignés
    # « Membre legacy #N ». PAS de LegacyUnresolvedRef pour ces noms : le corps
    # d'un document d'archive est FIGÉ à la création (enrich ne re-rend jamais
    # un corps), il n'y aurait rien à réparer au rejeu — l'import réel tourne
    # après l'identité (les noms résolvent), et le fallback reste traçable.
    class BaseImporter < Legacy::Importer
      def initialize(hub:, creator:, project:, parent:)
        @hub = hub
        @creator = creator
        @project = project
        @parent = parent
        super()
      end

      private

      attr_reader :hub, :creator, :project, :parent

      def attributes(_row) = {}

      def compose_document!(row, title:, body:)
        Recording.compose!(
          bucket: project, creator: creator, parent: parent,
          recordable: Document.new(body: body, **timestamp_attributes(row)),
          title: title
        ).recordable
      end

      def member_name(legacy_member_id)
        return nil if legacy_member_id.blank?
        LegacyRef.for("members", legacy_member_id)&.new_record&.name.presence ||
          "Membre legacy ##{legacy_member_id}"
      end

      def date(value)
        value.presence && value.to_date.to_s
      end

      def heading(text) = "<p><strong>#{Flatten.h(text)}</strong></p>"
    end
  end
end
