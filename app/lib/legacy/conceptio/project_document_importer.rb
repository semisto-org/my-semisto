module Legacy
  module Conceptio
    # Phase 7b — `design/project_document` → `Document` dans Docs & Files du projet
    # (parent = racine de l'outil vault, bucket = projet).
    #
    # Les FICHIERS binaires sont HORS PÉRIMÈTRE (C1, archive storage manquante) :
    # on importe les MÉTADONNÉES, et l'URL legacy (liens notion.so) est conservée
    # dans le corps riche du Document — son champ le plus naturel (Document n'a
    # ni colonne url ni notes ; CloudLink écarté : les 6 documents rattachés à un
    # projet sont des binaires SANS url, les 39 avec url sont orphelins).
    #
    # Colonnes legacy consommées :
    #   name        → titre du Recording
    #   url         → lien dans le corps (quand présent)
    #   category / phase / size / uploaded_by / uploaded_at → bloc de métadonnées
    #                 dans le corps (factuel, pour retrouver le fichier à C1)
    #   project_id  → projet (via LegacyRef, FK requise)
    #
    # ORPHELINS : 39/45 documents ont project_id NULL (artefacts d'import Notion,
    # jamais rattachés) — aucune destination possible (un Document vit dans le
    # vault d'UN projet). Comptés dans #orphans (M6 : pas de drop silencieux),
    # JAMAIS importés ni loggés non-résolus (rien à réparer : la FK est absente,
    # pas en attente). L'archive Notion (étape 11) les couvre.
    class ProjectDocumentImporter < BaseImporter
      attr_reader :orphans

      def initialize(hub:, creator:)
        @orphans = 0
        super
      end

      def legacy_table = "design_project_documents"
      def target_class = Document

      private

      # Rien d'enrichissable : titre sur le Recording, corps posé à la création.
      def attributes(_row) = {}

      def build_record(_attrs, row)
        if row[:project_id].blank?
          @orphans += 1
          return nil
        end
        project = resolve_project(row, row[:project_id])
        return nil unless project

        vault = tool_root(project, "vault")
        Recording.compose!(
          bucket: project, creator: creator, parent: vault,
          recordable: Document.new(body: body_html(row), **timestamp_attributes(row)),
          title: row[:name]
        ).recordable
      end

      # Bloc de métadonnées factuel (FR) — trace suffisante pour rapatrier le
      # binaire à C1 ou suivre le lien Notion d'origine.
      def body_html(row)
        h = ERB::Util.method(:html_escape)
        lines = []
        lines << %(Fichier d'origine : <a href="#{h.call(row[:url])}">#{h.call(row[:url])}</a>) if row[:url].present?
        lines << "Catégorie : #{h.call(row[:category])}" if row[:category].present?
        lines << "Phase : #{h.call(row[:phase])}" if row[:phase].present?
        lines << "Taille : #{ActiveSupport::NumberHelper.number_to_human_size(row[:size])} (binaire à rapatrier — archive legacy)" if row[:size].to_i.positive?
        lines << "Déposé par #{h.call(row[:uploaded_by])} le #{row[:uploaded_at].to_date}" if row[:uploaded_at].present?
        "<p>#{lines.join('<br>')}</p>"
      end
    end
  end
end
