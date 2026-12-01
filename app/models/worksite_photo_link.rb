# ISC-931 (#1051, phase 2) — LE RATTACHEMENT D'UNE PHOTO À CE QU'ELLE MONTRE.
#
# ═══ POURQUOI C'EST UN RECORDABLE, ET PAS UNE TABLE DE JOINTURE ══════════════
#
# La tentation était une table de jointure nue (`asset_id`, `subject_id`) : deux
# colonnes, aucun modèle, et le travail semblait fini. Il aurait alors fallu
# écrire À LA MAIN les commentaires (« cette photo montre la reprise, mais le
# collet est enterré »), le fil d'activité (« Michael a rattaché une photo au
# pommier »), la corbeille (retirer un rattachement posé par erreur, et pouvoir
# le restaurer) et la surface API. Quatre sous-systèmes réécrits à côté des
# quatre qui existent : l'architecture parallèle que l'ISA interdit.
#
# Recordable, ces quatre-là arrivent SANS UNE LIGNE de plus — ils sont hérités
# de la spine, comme pour un message ou une tâche. C'est tout l'intérêt du
# pattern Bucket/Recording, et c'est la raison d'être de ce fichier de 40 lignes
# là où une table de jointure en aurait demandé trois cents ailleurs.
#
# ═══ LES DEUX CLÉS ═══════════════════════════════════════════════════════════
#
# `asset_id` — l'identifiant IMMICH de la photo. Terranova ne stocke AUCUNE
# ligne par média : l'album se relit à chaque « Rafraîchir » et fabrique des
# objets `Media` neufs, donc une clé locale serait perdue à la relecture
# suivante. Même contrat de persistance que les positions manuelles de la
# phase 1. Corollaire tenu par tout le module : **rien n'est jamais écrit dans
# Immich**, la photo ne sait pas qu'on l'a rattachée.
#
# `subject_recording` — le `Recording` du marqueur de plante ou de l'élément de
# calque, jamais le recordable lui-même. C'est le Recording qui porte le statut
# (actif / archivé / corbeille) : viser la spine est ce qui rend « un élément
# corbeillé ne laisse pas un lien mort » vérifiable d'une seule requête, au lieu
# d'une jointure par nature d'élément.
class WorksitePhotoLink < ApplicationRecord
  include Recordable

  # Ce qu'une photo de chantier peut montrer. Deux natures, et c'est la liste
  # d'ISC-931 : un plant du plan, un élément de calque WASPA (mare, chemin,
  # cabane, passage de blaireaux). La garde vit sur la SPINE
  # (`Recording#photo_link_subject_is_attachable`) — l'API polymorphe compose
  # par le même chemin que l'écran, et une liste tenue au contrôleur serait
  # contournée par elle.
  SUBJECT_TYPES = %w[PlantMarker CanvasFeature].freeze

  belongs_to :subject_recording, class_name: "Recording"

  validates :asset_id, presence: true

  # LE FILTRE « PAS DE LIEN MORT », en un seul endroit. Un sujet mis à la
  # corbeille (ou archivé) cesse d'être nommé par les photos qu'il portait : le
  # rattachement n'est pas détruit — il se restaure avec son sujet — mais il ne
  # se rend plus. Écrit en sous-requête plutôt qu'en jointure : `WorksitePhotoLink`
  # touche `recordings` DEUX fois (le sien, celui du sujet), et deux jointures sur
  # la même table laissent Rails choisir un alias qu'on ne contrôle pas.
  scope :with_live_subject, -> { where(subject_recording_id: Recording.active.select(:id)) }

  # ── Les deux bords de la lecture ──────────────────────────────────────────
  #
  # ISC-931 exige que le lien se lise dans les DEUX SENS. Les deux requêtes
  # vivent ici, côte à côte : elles rendent des `Recording` (et non des
  # `WorksitePhotoLink`) parce que c'est la spine qui porte le statut, l'auteur,
  # la date et les commentaires que l'écran affiche.

  # Bord SUJET — « les photos de ce plant ». Vivants seulement : un rattachement
  # à la corbeille n'a plus à s'afficher sur la fiche.
  def self.recordings_for_subject(subject_recording)
    spine_scope(subject_recording.bucket_id)
      .where(recordable_id: where(subject_recording_id: subject_recording.id).select(:id))
  end

  # Bord PHOTO — « ce que montre cette photo », pour TOUT l'album d'un coup.
  # Une requête pour la page entière, clée par `asset_id` : la visionneuse
  # parcourt l'album, une requête par média en ferait cinquante.
  def self.recordings_by_asset(project)
    spine_scope(project.id)
      .where(recordable_id: with_live_subject.select(:id))
      .group_by { |recording| recording.recordable.asset_id }
  end

  def self.spine_scope(bucket_id)
    Recording.active.where(bucket_id: bucket_id, recordable_type: name)
             .preload(recordable: { subject_recording: :recordable })
             .order(:created_at, :id)
  end
  private_class_method :spine_scope

  def subject = subject_recording&.recordable

  # Le nom d'un sujet tel qu'il s'écrit à l'écran. Chaque nature a déjà le sien —
  # on le LIT, on ne le recopie pas : renommer un élément de calque doit changer
  # ce que la photo dit qu'elle montre, sans migration de données.
  #
  # Méthode de CLASSE parce que les deux bords en ont besoin et qu'ils ne partent
  # pas du même objet : la visionneuse nomme les sujets QU'ON PEUT ENCORE
  # rattacher (des recordings, sans lien), la fiche nomme celui d'un lien posé.
  # Deux copies auraient divergé au premier libellé qui change.
  def self.label_for(subject_recording)
    case subject_recording&.recordable
    when PlantMarker
      subject_recording.recordable.display_species.presence ||
        I18n.t("conceptio.editor.marker_panel.unknown_species")
    when CanvasFeature then subject_recording.recordable.display_label
    else subject_recording&.title.to_s
    end
  end

  def subject_label = self.class.label_for(subject_recording)

  # Le TITRE du recording, celui que liront la recherche, l'activité et la
  # corbeille. « Photo de « Pommier » » et non « WorksitePhotoLink #42 » : un
  # élément de la spine qui ne se nomme pas est un élément qu'on ne retrouve pas.
  def recording_title = I18n.t("conceptio.worksite.links.recording_title", subject: subject_label)
end
