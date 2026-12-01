module Legacy
  module Structurel
    # Structurel — `guild` → `Project` (kind: circle, décision ISA L.612 : les
    # cercles VIVANTS doivent exister).
    #
    # Une guilde legacy = un cercle du hub. C'est une RACINE du lot : documents
    # de guilde, task_lists(Guild), actions(guild_id) et adhésions s'y
    # rattachent via LegacyRef("guilds").
    #
    # Colonnes legacy consommées :
    #   name        → Project.name
    #   description → Project.description (ActionText depuis 2026-07-07 : le
    #                 HTML legacy TipTap passe tel quel, il se REND dans l'UI)
    #   notes       → concaténées à la description
    #   color       → Project.color (nom Tailwind legacy → hex, GUILD_COLORS ;
    #                 inconnu → non posé)
    #   created_at / updated_at → posés à la création (fidélité M2, socle)
    #
    # NON MAPPÉES (rapport de PR) : guild_type (« network » sur les 4 lignes,
    # aucune variance), leader_id (NULL sur les 4 lignes au snapshot ; pas de
    # rôle par projet en v1), icon (pas de champ cible), lab_id (mono-lab).
    class GuildImporter < BaseImporter
      # Outils d'un cercle vivant : annonces, to-dos, docs, calendrier, chat —
      # le todoset et le vault accueillent les task_lists/documents importés.
      TOOLS = %w[message_board todoset vault schedule campfire].freeze

      # Noms de couleur legacy → hex (palette Tailwind 500, valeurs affichables).
      GUILD_COLORS = {
        "blue" => "#3b82f6", "indigo" => "#6366f1", "slate" => "#64748b",
        "orange" => "#f97316", "teal" => "#14b8a6", "green" => "#22c55e",
        "red" => "#ef4444", "purple" => "#a855f7", "pink" => "#ec4899",
        "amber" => "#f59e0b"
      }.freeze

      def legacy_table = "guilds"
      def target_class = Project

      private

      # Enrichissables au rejeu (la prod vivante fait foi).
      def attributes(row)
        { name: row[:name].presence, description: description(row) }.compact
      end

      # Posés à la SEULE création.
      def create_only_attributes(row)
        { hub: hub, creator: creator, kind: "circle",
          color: GUILD_COLORS[row[:color].to_s] }.compact
      end

      def after_import_row(project, _row, _ref)
        TOOLS.each do |kind|
          project.install_tool!(kind: kind, creator: creator) unless project.tools.exists?(kind: kind)
        end
      end

      def description(row)
        parts = [ row[:description], row[:notes] ].map { |v| v.to_s.strip }.reject(&:blank?)
        parts.map { |v| Legacy::Importer.rich_body(v) }.join.presence
      end
    end
  end
end
