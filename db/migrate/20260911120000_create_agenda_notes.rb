# ISC-1064 (#1169) — LA NOTE PARTAGÉE D'UN POINT D'ORDRE DU JOUR.
#
# Une SECONDE surface de notes, à côté de `meeting_notes` — qui reste ce qu'elle
# est : la note PERSONNELLE de chacun. Celle-ci est la note DE LA RÉUNION sur un
# point : une seule par point (l'unicité est posée par la base, pas par une
# promesse d'application), écrite par quiconque a accès à l'événement, créée
# implicitement à la première écriture.
#
# `updated_by_id` n'est pas un `creator_id` : la note n'appartient à personne,
# elle porte seulement la trace de LA DERNIÈRE plume — c'est ce que le pied de
# la modale affiche, et c'est tout ce dont le verrou souple a besoin pour dire
# « Maëlle prend les notes ».
#
# Pas de table pour le verrou de plume : il vit en cache partagé (Solid Cache),
# TTL 30 s. Un verrou qui tombe tout seul n'a rien à faire dans une base.
class CreateAgendaNotes < ActiveRecord::Migration[8.1]
  def change
    create_table :agenda_notes do |t|
      # `index: { unique: true }` — UNE note par point, jamais deux. C'est aussi
      # ce qui rend l'upsert de l'autosave sûr : deux sauvegardes qui se croisent
      # à la première écriture font lever `RecordNotUnique` et le contrôleur
      # rejoue sur la ligne gagnante (patron `MeetingNote`).
      t.references :agenda_item, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :updated_by, null: true, foreign_key: { to_table: :users }
      t.timestamps
    end
  end
end
