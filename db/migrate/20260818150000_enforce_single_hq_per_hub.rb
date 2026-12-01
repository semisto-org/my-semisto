# #731 — l'ISA (ISC-38) veut UN projet `kind: "hq"` par hub ; le hub 1 en
# comptait six de trop et `Hub#ensure_hq!` tombait sur une guilde au hasard
# (« Événements du hub » atterrissait dans « Guilde communication »).
# Décision Michael 2026-08-18 : le projet 193 « Semisto HQ » est LE QG unique.
class EnforceSingleHqPerHub < ActiveRecord::Migration[8.1]
  # Les six faux QG du hub 1, identifiés un à un en prod le 2026-08-18 :
  # Base de connaissances (4), Guilde administrative (5), Guilde IT (6),
  # Guilde communication (7), Coordination du Design Labs (124), Hortifolies 2026 (127).
  FALSE_HQ_IDS = [ 4, 5, 6, 7, 124, 127 ].freeze
  TRUE_HQ_ID = 193

  def up
    # Les fiches Contacts nées dans un faux QG déménagent vers le vrai, AVANT le
    # re-kind (le WHERE s'appuie dessus). Sous-arbre complet : une fiche porte
    # des commentaires, l'isolation par bucket doit suivre.
    if select_value("SELECT id FROM projects WHERE id = #{TRUE_HQ_ID} AND kind = 'hq'")
      execute <<~SQL
        WITH RECURSIVE subtree AS (
          SELECT id FROM recordings
            WHERE recordable_type = 'Contact' AND bucket_id IN (#{FALSE_HQ_IDS.join(',')})
          UNION ALL
          SELECT r.id FROM recordings r JOIN subtree s ON r.parent_id = s.id
        )
        UPDATE recordings SET bucket_id = #{TRUE_HQ_ID} WHERE id IN (SELECT id FROM subtree)
      SQL

      execute "UPDATE projects SET kind = 'circle' WHERE id IN (#{FALSE_HQ_IDS.join(',')}) AND kind = 'hq'"
      # Parité Basecamp : la Company HQ est visible de toute la boîte. Constat du
      # 18/08 : PATCH /projects ignore `access`, 193 était resté invite_only.
      execute "UPDATE projects SET access = 'all_access' WHERE id = #{TRUE_HQ_ID} AND kind = 'hq'"
    end

    # Bruyant, jamais silencieux : si un hub viole encore l'invariant, on veut le
    # savoir ICI, pas au premier `ensure_hq!` qui retombera au hasard.
    offenders = select_rows("SELECT hub_id, COUNT(*) FROM projects WHERE kind = 'hq' GROUP BY hub_id HAVING COUNT(*) > 1")
    if offenders.any?
      raise "Invariant QG violé — plusieurs projets hq pour les hubs : #{offenders.map(&:first).join(', ')}"
    end

    add_index :projects, :hub_id, unique: true, where: "kind = 'hq'", name: "index_projects_single_hq_per_hub"
  end

  def down
    remove_index :projects, name: "index_projects_single_hq_per_hub"
    # Les données re-kindées ne se restaurent pas : la décision est produit, pas technique.
  end
end
