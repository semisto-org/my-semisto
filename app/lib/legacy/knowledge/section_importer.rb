module Legacy
  module Knowledge
    # Knowledge — `knowledge_section` → DOSSIER (Vault enfant) du vault du
    # projet « Base de connaissances (archive) ».
    #
    # Colonnes legacy consommées :
    #   name        → titre du dossier
    #   position    → Recording.position
    #   description → Document « À propos » DANS le dossier (si présente)
    #   created_at/updated_at → posés sur le recordable à la création
    #
    # NON MAPPÉES : created_by_id (métadonnée d'auteur d'un dossier — pas de
    # champ cible), projectable_* (NULL au snapshot — le rattachement est le
    # projet d'archive par décision lot B).
    class SectionImporter < Legacy::Importer
      def initialize(hub:, creator:, project:)
        @hub = hub
        @creator = creator
        @project = project
        super()
      end

      def legacy_table = "knowledge_sections"
      def target_class = Vault

      private

      attr_reader :hub, :creator, :project

      def attributes(_row) = {}

      def build_record(_attrs, row)
        vault = project.tools.find_by(kind: "vault").root_recording
        folder = Recording.compose!(
          bucket: project, creator: creator, parent: vault,
          recordable: Vault.new(**timestamp_attributes(row)),
          title: row[:name].presence || "Section", position: row[:position]
        )
        if row[:description].present?
          Recording.compose!(
            bucket: project, creator: creator, parent: folder,
            recordable: Document.new(body: Flatten.paragraphs(row[:description])),
            title: "À propos"
          )
        end
        folder.recordable
      end
    end
  end
end
