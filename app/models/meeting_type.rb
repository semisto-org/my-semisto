# Phase 12 T1 (ISC-810) — le type de réunion d'un hub (« Semisto Day »…). C'est
# le fil qui relie les éditions d'une même réunion récurrente : les liens
# précédent/suivant d'aujourd'hui, « La dernière fois » et la page du type
# demain. Référentiel scopé hub — jamais partagé entre hubs (isolation).
class MeetingType < ApplicationRecord
  belongs_to :hub
  # Supprimer un type ne supprime pas les réunions qui l'ont porté : elles
  # redeviennent des événements sans type (D1 — le type est optionnel).
  has_many :schedule_entries, dependent: :nullify
  # ISC-1564 — les « Liens utiles » du type, gérés dans les Réglages du hub et
  # montrés sur la fiche de chaque réunion de ce type. Ils partent avec lui : un
  # lien sans type n'a plus d'endroit où s'afficher.
  has_many :links, -> { order(:position, :id) }, class_name: "MeetingTypeLink", dependent: :destroy, inverse_of: :meeting_type

  # 2026-11-27 — sans casse : « Comité » et « comité » seraient deux lignées
  # pour une même réunion. Le nom est nettoyé de ses espaces de bord.
  normalizes :name, with: ->(n) { n.to_s.squish }
  validates :name, presence: true, uniqueness: { scope: :hub_id, case_sensitive: false }

  # T10 (ISC-834) — TOUTES les éditions de ce type, bornées à ce que CE lecteur
  # a le droit de voir. Même garde que `ScheduleEntry#previous_meeting`, et pour
  # la même raison : les éditions vivent dans des projets différents du hub, et
  # une page qui listerait celles d'un projet fermé serait une porte dérobée.
  # De la plus récente à la plus ancienne — on vient y chercher la dernière fois
  # avant l'archéologie. Corbeille et archives exclues (`active`).
  def editions_visible_to(viewer)
    visible = Recording.visible_to(viewer, hub).active.where(recordable_type: "ScheduleEntry")
    ScheduleEntry.where(meeting_type_id: id).where(id: visible.select(:recordable_id))
                 .where.not(starts_at: nil)
                 .order(starts_at: :desc)
  end
end
