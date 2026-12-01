module Legacy
  module Structurel
    # Structurel — `project_membership` (polymorphe) → `ProjectMembership`.
    #
    # Le legacy porte les adhésions de QUATRE porteurs (Guild / PoleProject /
    # Academy::Training / Design::Project) — tous des Project côté cible.
    # Résolution du User : member_id → LegacyRef("members") → member.user ;
    # membre sans User (pas d'accès Terranova) → non résolu (loggé), réparé au
    # rejeu quand le membre est promu (healing).
    #
    # PLUSIEURS RÔLES = UNE ADHÉSION (patron Conceptio::TeamMemberImporter) : le
    # legacy est unique par (porteur, membre, rôle) → UNE ProjectMembership
    # (unique par projet+user), les LegacyRef multiples pointant la même
    # adhésion. Les 45 lignes Design::Project peuvent recouper les adhésions
    # déjà créées par design_team_members : même fusion silencieuse.
    #
    # Colonnes legacy consommées :
    #   projectable_type/id → Project (via LegacyRef des 4 tables porteuses)
    #   member_id           → User (via Member)
    #   pinned_at           → starred (épinglé legacy = étoilé cible), création seule
    #   last_visited_at     → last_visited_at, création seule
    #   created_at/updated_at → posés à la création
    #
    # NON MAPPÉES (rapport de PR) : role (member/designer/butineur/
    # project-manager — pas de rôle par projet en v1, rôles = admin/membre par
    # hub), is_paid, position (ordre d'affichage legacy), joined_at (≈ created_at).
    class ProjectMembershipImporter < BaseImporter
      def legacy_table = "project_memberships"
      def target_class = ProjectMembership

      private

      def attributes(_row) = {}

      # Deuxième rôle du même membre sur le même projet (ou recoupement avec
      # design_team_members) → réutilise l'adhésion existante.
      def match_existing(row)
        table = PORTEUR_TABLES[row[:projectable_type].to_s]
        return nil unless table
        project = LegacyRef.for(table, row[:projectable_id])&.new_record
        user = LegacyRef.for("members", row[:member_id])&.new_record&.user
        return nil unless project && user
        ProjectMembership.find_by(project: project, user: user)
      end

      def build_record(_attrs, row)
        project = resolve_porteur(row, type: row[:projectable_type], id: row[:projectable_id], fk_column: "projectable_id")
        return nil unless project

        member = resolve!(row, fk_column: "member_id", legacy_table: "members", legacy_id: row[:member_id])
        return nil unless member
        unless member.user
          unresolved!(row, fk_column: "member_id", target_table: "members", target_legacy_id: row[:member_id])
          return nil
        end

        ProjectMembership.new(
          project: project, user: member.user,
          starred: row[:pinned_at].present?, last_visited_at: row[:last_visited_at],
          **timestamp_attributes(row)
        )
      end
    end
  end
end
