module Legacy
  module Structurel
    # Structurel — `album` → DOSSIER de Docs & Files (Vault enfant du vault du
    # porteur — les sous-dossiers sont des Vault enfants, cf. VaultsController).
    #
    # Porteurs au snapshot : Academy::Training (3, vault installé au besoin sur
    # le projet academy) et NULL (3, « Cursus », « Favoris »… → vault du HQ).
    #
    # Colonnes legacy consommées :
    #   title       → titre du dossier
    #   albumable_* → projet porteur (LegacyRef) ou HQ
    #   description → Document « À propos de l'album » DANS le dossier (si
    #                 présente — un Vault n'a pas de corps)
    #   created_at/updated_at → posés sur le recordable à la création
    #
    # NON MAPPÉES : status (« active » sur les 6 lignes), deleted_at (M5 à
    # l'extraction, cascade sur les médias). Les BINAIRES des médias = C1.
    class AlbumImporter < BaseImporter
      def legacy_table = "albums"
      def target_class = Vault

      private

      def attributes(_row) = {}

      def build_record(_attrs, row)
        project = porteur(row)
        return nil unless project

        vault = tool_root!(project, "vault")
        folder = Recording.compose!(
          bucket: project, creator: creator, parent: vault,
          recordable: Vault.new(**timestamp_attributes(row)),
          title: row[:title].presence || "Album"
        )
        if row[:description].present?
          Recording.compose!(
            bucket: project, creator: creator, parent: folder,
            recordable: Document.new(body: Flatten.paragraphs(row[:description])),
            title: "À propos de l'album"
          )
        end
        folder.recordable
      end

      def porteur(row)
        return hq if row[:albumable_type].blank?
        resolve_porteur(row, type: row[:albumable_type], id: row[:albumable_id], fk_column: "albumable_id")
      end
    end
  end
end
