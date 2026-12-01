module Legacy
  module Conceptio
    # Phase 7b — `design/team_member` → `ProjectMembership` (non recordable).
    #
    # Un membre de l'équipe design = une adhésion au projet. Résolution du User :
    # member_id legacy (numérique) → LegacyRef("members") → Member → member.user.
    # Membre sans User (pas d'accès Terranova) → non résolu (loggé) : l'adhésion
    # se répare au rejeu quand le membre est promu utilisateur (healing).
    #
    # PLUSIEURS RÔLES = UNE ADHÉSION : le legacy est unique par (projet, membre,
    # rôle) — « Julie designer » + « Julie project-manager » = deux lignes legacy →
    # UNE seule ProjectMembership (unique par projet+user), les deux LegacyRef
    # pointant la même adhésion (match_existing).
    #
    # NON MAPPÉES (rapport de PR) : role / is_paid (pas de rôle par projet en v1 —
    # rôles = admin/membre par hub), assigned_at (≈ created_at legacy, posé),
    # member_name / member_email / member_avatar (dénormalisés, portés par le User).
    class TeamMemberImporter < BaseImporter
      def legacy_table = "design_team_members"
      def target_class = ProjectMembership

      private

      def attributes(_row) = {}

      # Deuxième rôle du même membre sur le même projet → réutilise l'adhésion
      # existante (résolution silencieuse : les logs de FK restent à build_record).
      def match_existing(row)
        project = LegacyRef.for("design_projects", row[:project_id])&.new_record
        user = LegacyRef.for("members", row[:member_id])&.new_record&.user
        return nil unless project && user
        ProjectMembership.find_by(project: project, user: user)
      end

      def build_record(_attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project

        member = resolve!(row, fk_column: "member_id", legacy_table: "members", legacy_id: row[:member_id])
        return nil unless member
        unless member.user
          unresolved!(row, fk_column: "member_id", target_table: "members", target_legacy_id: row[:member_id])
          return nil
        end

        ProjectMembership.new(project: project, user: member.user, **timestamp_attributes(row))
      end
    end
  end
end
