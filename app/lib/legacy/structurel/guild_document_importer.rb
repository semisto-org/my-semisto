module Legacy
  module Structurel
    # Structurel — `guild_document` → `Document` dans Docs & Files du cercle
    # (parent = racine de l'outil vault, bucket = projet-cercle).
    #
    # Comme Conceptio::ProjectDocumentImporter : les FICHIERS binaires sont HORS
    # PÉRIMÈTRE (C1, ré-attachement depuis LEGACY_STORAGE_ROOT) — on importe les
    # MÉTADONNÉES en corps riche, trace suffisante pour rapatrier le binaire.
    #
    # Colonnes legacy consommées :
    #   name           → titre du Recording
    #   tags (jsonb)   → ligne « Étiquettes » du corps
    #   uploaded_by_id → ligne « Déposé par » (nom du Member via LegacyRef)
    #   guild_id       → cercle (via LegacyRef, FK requise)
    class GuildDocumentImporter < BaseImporter
      def legacy_table = "guild_documents"
      def target_class = Document

      private

      # Rien d'enrichissable : titre sur le Recording, corps posé à la création.
      def attributes(_row) = {}

      def build_record(_attrs, row)
        project = resolve!(row, fk_column: "guild_id", legacy_table: "guilds", legacy_id: row[:guild_id])
        return nil unless project

        vault = tool_root!(project, "vault")
        Recording.compose!(
          bucket: project, creator: creator, parent: vault,
          recordable: Document.new(body: body_html(row), **timestamp_attributes(row)),
          title: row[:name].presence || "Document"
        ).recordable
      end

      def body_html(row)
        tags = Array(row[:tags].is_a?(String) ? (JSON.parse(row[:tags]) rescue []) : row[:tags])
        uploader = LegacyRef.for("members", row[:uploaded_by_id])&.new_record&.name
        Flatten.line("Étiquettes", tags.join(", ")) +
          Flatten.line("Déposé par", uploader) +
          "<p>Binaire à rapatrier (C1, archive legacy).</p>"
      end
    end
  end
end
