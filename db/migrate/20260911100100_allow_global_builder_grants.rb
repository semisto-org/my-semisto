# ISC-1134 — le grant `builder` est GLOBAL, comme `planto` : il ouvre les
# pouvoirs de traitement sur un produit unique, qu'aucun hub ne possède.
#
# La contrainte posée avec Planto nommait `planto` en dur (« planto ⇒ hub nul ;
# tout le reste ⇒ hub obligatoire ») : elle refusait donc en base un grant
# builder sans hub, quoi qu'en dise le modèle. Elle est réécrite autour de la
# LISTE des interfaces globales — la prochaine s'ajoutera au même endroit.
#
# DEUX PRÉCAUTIONS, posées après que cette migration a fait tomber la prod le
# 2026-09-11 (conteneur en boucle : `db:prepare` échoue, `bin/docker-entrypoint`
# est en `bash -e`, le conteneur sort, Coolify le relance) :
#
# 1. **La contrainte d'avant peut ne pas exister.** En production elle était
#    absente alors que la migration de #202 y figurait comme « up » : la base a
#    été montée par chargement de schéma, qui déclare toutes les migrations
#    appliquées sans les exécuter. On ne suppose donc plus l'état d'avant —
#    `if_exists` rend le retrait idempotent, ici comme dans `down`.
# 2. **Les lignes d'avant peuvent violer l'invariant**, précisément parce que la
#    base ne l'a jamais fait respecter. Poser la contrainte en bloc les ferait
#    échouer, et une migration qui échoue au boot = une prod à terre. On mesure
#    d'abord : base saine → contrainte VALIDÉE (le cas normal) ; lignes fautives
#    → contrainte posée `NOT VALID`, qui garde TOUTE écriture future, et le
#    nombre de lignes à réparer est dit à voix haute plutôt que masqué.
class AllowGlobalBuilderGrants < ActiveRecord::Migration[8.1]
  GLOBALES = "('planto', 'builder')".freeze
  NOM = "interface_grants_hub_presence".freeze

  def up
    remove_check_constraint :interface_grants, name: NOM, if_exists: true

    fautives = compter_les_fautives
    if fautives.positive?
      say "#{fautives} grant(s) violent l'invariant hub/interface : contrainte posée NOT VALID, " \
          "les écritures futures sont gardées, ces lignes restent à réparer à la main."
    end

    add_check_constraint :interface_grants, invariant(GLOBALES), name: NOM, validate: fautives.zero?
  end

  def down
    remove_check_constraint :interface_grants, name: NOM, if_exists: true
    add_check_constraint :interface_grants, invariant("('planto')"), name: NOM, validate: false
  end

  private
    def invariant(globales)
      "(interface::text IN #{globales} AND hub_id IS NULL) OR " \
      "(interface::text NOT IN #{globales} AND hub_id IS NOT NULL)"
    end

    def compter_les_fautives
      connection.select_value(
        "SELECT COUNT(*) FROM interface_grants WHERE NOT (#{invariant(GLOBALES)})"
      ).to_i
    end
end
