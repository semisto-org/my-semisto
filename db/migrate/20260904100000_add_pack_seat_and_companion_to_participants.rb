# #1076 — LE SIÈGE D'UN PACK EST PAYÉ PAR LE PACK, JAMAIS PAR LA CATÉGORIE.
#
# Deux colonnes, et elles disent la même chose vue des deux bouts :
#
#   • `pack_seat` — « la place de cette personne est comprise dans un pack ».
#     `Participant#expected_cents` additionnait le prix de la catégorie ET le
#     sous-total des packs. Or l'inscription publique donne à l'inscrit·e
#     principal·e d'un pack la catégorie du PREMIER SIÈGE du pack : la place était
#     comptée deux fois (980 + 1 700 = 2 680 attendus pour un duo à 1 700 € payé
#     en entier). Le drapeau est posé à l'inscription, jamais deviné.
#
#   • `companion_of_participant_id` — le lien accompagnant·e → inscrit·e
#     principal·e, jusqu'ici enfoui dans `form_data["companion_of"]` (un e-mail,
#     donc un lien qui casse dès qu'on corrige une adresse). L'accompagnant·e n'a
#     ni pack ni paiement : sans ce lien, iel passait pour impayé·e et gonflait le
#     reste à encaisser.
#
# Le rattrapage relit les inscriptions existantes : `form_data["pricing"]`
# commence par « pack- » (le formulaire public a vendu un pack) pour le siège
# principal, `form_data["companion_of"]` pour le lien. En SQL, sans modèle : une
# migration qui dépend des classes de l'app casse à la première renommée.
class AddPackSeatAndCompanionToParticipants < ActiveRecord::Migration[8.1]
  def up
    add_column :participants, :pack_seat, :boolean, default: false, null: false
    add_reference :participants, :companion_of_participant, null: true, index: true,
                  foreign_key: { to_table: :participants, on_delete: :nullify }

    # `self.class.` — `backfill!` est une méthode DE CLASSE (c'est ce qui la rend
    # appelable seule depuis un test ou une console). L'appeler nue depuis `up`,
    # qui est une méthode d'instance, lève `NoMethodError` : la migration échoue,
    # et elle échoue au DÉMARRAGE DU CONTENEUR, dans le `db:prepare` de
    # `bin/docker-entrypoint`. Le défaut est resté invisible parce que la
    # migration était datée AVANT une autre déjà sur `main` : `db:schema:load` la
    # déclarait appliquée sans jamais l'exécuter, et aucune porte ne la jouait.
    # Renumérotée ET corrigée.
    self.class.backfill!
  end

  # Le RATTRAPAGE, appelable seul : c'est ce qui se teste (`participant_backfill_test`)
  # et ce qu'on rejoue si un import ramène des inscriptions au vieux format. Idempotent —
  # il ne pose que ce qui manque, et repasser dessus ne change rien.
  def self.backfill!(connection = ActiveRecord::Base.connection)
    # 1. Le siège principal d'un pack : tarif choisi « pack-… » ET pack réellement
    #    sélectionné. Un pack ajouté À LA MAIN par la coordination (add_selection)
    #    n'a pas de `pricing` : il reste ADDITIF, comme aujourd'hui.
    connection.execute(<<~SQL.squish)
      UPDATE participants p
         SET pack_seat = TRUE
       WHERE p.form_data->>'pricing' LIKE 'pack-%'
         AND EXISTS (SELECT 1 FROM registration_packs rp WHERE rp.participant_id = p.id)
    SQL

    # 2. L'accompagnant·e : même liste d'inscriptions (même recording parent), et
    #    l'e-mail de `companion_of` retrouve la personne principale sans tenir
    #    compte de la casse. Sa place est dans le pack de l'autre → `pack_seat`.
    connection.execute(<<~SQL.squish)
      UPDATE participants comp
         SET companion_of_participant_id = main.id, pack_seat = TRUE
        FROM recordings cr
        JOIN recordings mr ON mr.parent_id = cr.parent_id
                          AND mr.recordable_type = 'Participant'
                          AND mr.status = 'active'
        JOIN participants main ON main.id = mr.recordable_id
        JOIN contacts mc ON mc.id = main.contact_id
       WHERE cr.recordable_type = 'Participant'
         AND cr.recordable_id = comp.id
         AND cr.status = 'active'
         AND COALESCE(comp.form_data->>'companion_of', '') <> ''
         AND mc.email IS NOT NULL
         AND LOWER(mc.email) = LOWER(comp.form_data->>'companion_of')
         AND main.id <> comp.id
         AND main.status <> 'cancelled'
         AND comp.companion_of_participant_id IS NULL
    SQL
  end

  def down
    remove_reference :participants, :companion_of_participant, foreign_key: { to_table: :participants }
    remove_column :participants, :pack_seat
  end
end
