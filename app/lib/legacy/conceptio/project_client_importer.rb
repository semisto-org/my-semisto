module Legacy
  module Conceptio
    # 7b.4-V1.x T4 (ISC-518, D8) — `design_project_clients` → `ProjectHolder`.
    #
    # Cette table était déclarée « sans cible v1 » tant que le porteur n'avait
    # pas de place dans Terranova. D8 lui en donne une : le porteur est un
    # Contact du CRM, et c'est ce lien qui lui ouvre « Mon jardin » dans My
    # Semisto. 7 lignes dans le snapshot réel.
    #
    # Le contact vient de l'import Contacto (LegacyRef `contacts`) : non résolu →
    # différé, jamais perdu.
    class ProjectClientImporter < BaseImporter
      def legacy_table = "design_project_clients"
      def target_class = ProjectHolder

      private

      def attributes(row)
        { primary: row[:is_primary] || false, position: row[:position].to_i }
      end

      def build_record(attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project

        contact = resolve!(row, fk_column: "contact_id", legacy_table: "contacts", legacy_id: row[:contact_id])
        return nil unless contact
        # Un contact d'un autre hub que le projet ne peut pas en être porteur
        # (le modèle le refuserait) : on le compte comme non importable.
        return nil unless contact.hub_id == project.hub_id

        ProjectHolder.create!(project: project, contact: contact,
                              primary: attrs[:primary], position: attrs[:position])
      end
    end
  end
end
