module Legacy
  # Phase 6.2 (run réel 2026-07-06) — EXTRACTION identité de l'ancienne app vers
  # les formes attendues par MemberImporter (#members) et ContactImporter
  # (#contacts). Même pattern que PlantExtractor : pass-through SQL + agrégations
  # de jointures, aucune transformation métier (elle vit dans les importeurs).
  #
  # Agrégations :
  #   • members  ← `members` + `member_roles.role` groupés par member_id
  #                (+ lab_ids depuis `lab_memberships` — vide en prod réelle,
  #                le default_hub de MemberImporter prend le relais) ;
  #   • contacts ← `contacts` (hors soft-deleted, décision M5 2026-07-06 : un
  #                contact supprimé dans l'ancienne app ne ressuscite pas —
  #                compté dans #deleted_contacts_excluded pour le rapport de
  #                réconciliation) + `contact_tags.name` groupés par contact_id,
  #                organisations d'abord (la self-FK organization_id se résout
  #                au premier run).
  class IdentityExtractor
    attr_reader :deleted_contacts_excluded

    def initialize(connection: PlantExtractor.legacy_connection)
      @connection = connection
      @deleted_contacts_excluded = 0
    end

    def members
      roles = group_values("SELECT member_id, role FROM member_roles", key: "member_id", value: "role")
      labs  = group_values("SELECT member_id, lab_id FROM lab_memberships", key: "member_id", value: "lab_id")
      rows("SELECT * FROM members ORDER BY id").map do |row|
        row.merge(roles: roles.fetch(row[:id], []), lab_ids: labs.fetch(row[:id], []))
      end
    end

    def contacts
      tags = group_values("SELECT contact_id, name FROM contact_tags", key: "contact_id", value: "name")
      all = rows("SELECT * FROM contacts ORDER BY (contact_type = 'organization') DESC, id")
      live, deleted = all.partition { |row| row[:deleted_at].nil? }
      @deleted_contacts_excluded = deleted.size
      live.map { |row| row.merge(tags: tags.fetch(row[:id], [])) }
    end

    private

    def rows(sql)
      @connection.select_all(sql).to_a.map(&:symbolize_keys)
    end

    def group_values(sql, key:, value:)
      @connection.select_all(sql).to_a
        .group_by { |r| r.fetch(key) }
        .transform_values { |rs| rs.map { |r| r.fetch(value) } }
    end
  end
end
