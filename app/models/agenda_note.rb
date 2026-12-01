# ISC-1064→1069 (R3 Réunions, #1169) — LA NOTE PARTAGÉE D'UN POINT D'ORDRE DU
# JOUR : ce que le scribe écrit pendant qu'on traite le point, sous les yeux de
# tout le monde.
#
# ── Pourquoi une SECONDE surface de notes ────────────────────────────────────
# `MeetingNote` est la note de CHACUN (une par événement × personne) : personne
# n'écrit dans celle d'un autre, donc aucun conflit d'édition par construction.
# Michael, le 2026-09-09 : « dans le passé, on avait quelqu'un qui prenait notes
# de tout pendant la réunion […] il suit l'ordre du jour et il prend des notes
# pour chaque point ». Ce sont deux objets différents, et le premier ne devient
# pas le second : les notes de séance personnelles restent exactement ce
# qu'elles sont, on pose une note DE LA RÉUNION, rattachée au POINT.
#
# ── La garde AU MODÈLE, et ce qu'elle N'EST PAS ──────────────────────────────
# Il n'y a NI garde organisateur (contrairement à `AgendaItem`), NI garde auteur
# (contrairement à `MeetingNote`) : c'est une note de la réunion, pas de
# quelqu'un, et le « scribe » est un fait d'usage, jamais un rôle en base
# (ISC-1067). La frontière d'accès est celle de la PAGE — `visible_recording!`
# côté écran, `visible_recordings` côté API — et c'est la seule.
#
# Ce qui EST gardé ici, parce que ce sont des invariants du modèle :
#   • une PAUSE n'a pas de note (on ne documente pas un café) ;
#   • une SAUVEGARDE DE FOND NE VIDE JAMAIS RIEN (règle générale de l'ISA,
#     2026-09-09) — voir `write!`.
class AgendaNote < ApplicationRecord
  # ISC-1072 (#1170) — « aucune action qui crée des données sur le projet ».
  # « Quiconque VOIT l'événement écrit » a changé de sens le 2026-09-09 : depuis
  # « pas de projet secret », tout membre du hub OUVRE n'importe quel projet en
  # lecture (`visible_recording!` résout désormais par `openable_recordings`).
  # Sans cette garde, un simple lecteur écrirait la note partagée d'une réunion
  # d'un projet où il n'est pas invité — l'ouverture voulue par #1169 porte sur
  # les RÔLES de la réunion (ni organisateur, ni auteur), jamais sur la frontière
  # du projet. Même concern, même refus (403), même étage que `MeetingNote` et
  # `AgendaItem`.
  include ProjectWriteGuarded

  # Le refus NOMMÉ d'écrire sur une pause : l'API le traduit en 422
  # `pause_has_no_note`, l'écran en 422 tout court. Jamais un `invalid`
  # fourre-tout — un client doit pouvoir distinguer ce cas d'un autre.
  class PauseHasNoNote < StandardError; end

  # L'extrait qui se lit SOUS le titre du point, dans la ligne de l'ODJ, pour
  # qu'on voie d'un coup d'œil quels points ont été documentés (ISC-1065).
  EXCERPT_LENGTH = 90

  belongs_to :agenda_item
  # PAS un `creator` : la note n'appartient à personne. `last_author` est la
  # trace de la dernière plume — ce que le pied de la modale affiche.
  belongs_to :last_author, class_name: "User", foreign_key: "updated_by_id", optional: true
  has_rich_text :body

  validates :agenda_item_id, uniqueness: true
  validate :pas_sur_une_pause

  # ── Live ──────────────────────────────────────────────────────────────────
  # Depuis ISC-1437 (2026-09-21), le corps de la note est un document Yjs
  # co-édité (`CollabDoc`, `CollabDocChannel`) : c'est le CRDT qui met tout le
  # monde d'accord, caractère par caractère, et plus une diffusion Turbo. Ce
  # modèle garde la COPIE HTML — ce que lisent l'extrait de la ligne de l'ODJ,
  # le mur de projection, l'API et la page après coup — et ne rejoue, à chaque
  # sauvegarde, que ce qui en dérive, par la porte unique `AgendaItem.diffuser`.
  after_commit :diffuser, on: [ :create, :update ]

  # « La note dit-elle quelque chose ? » — un rich text vide n'est PAS nil :
  # ActionText garde un `<div>` vide dès qu'on a ouvert l'éditeur sans rien
  # écrire (même piège que `MeetingNote#content?` et `ScheduleEntry#minutes?`).
  def content? = body.present? && body.to_plain_text.strip.present?

  def plain_text = body&.to_plain_text.to_s.strip

  def excerpt(length = EXCERPT_LENGTH) = plain_text.squish.truncate(length)

  # ── L'UNIQUE PORTE D'ÉCRITURE ──────────────────────────────────────────────
  #
  # `background:` dit d'où vient la sauvegarde : `false` = un geste humain
  # (frappe débattue, fermeture de la modale), `true` = une sauvegarde DE FOND
  # (le flush que le contrôleur Stimulus joue dans `disconnect()`).
  #
  # POURQUOI CETTE DISTINCTION EXISTE, et pourquoi elle est AU MODÈLE. Michael a
  # perdu des notes écrites avant une réunion (ISA, 2026-09-09). Le mécanisme :
  # Turbo prend un CLONE DE CACHE de la page avant chaque visite, ce clone
  # déclenche `disconnect()` sur les contrôleurs, et sur le clone l'élément
  # `lexxy-editor` n'est PAS hydraté — sa `value` est une chaîne vide qui ne veut
  # RIEN dire. Une sauvegarde sans garde envoie alors un corps vide et écrase la
  # note. La règle générale qui en sort : **une sauvegarde de fond ne vide jamais
  # rien** — vider est un geste humain explicite.
  #
  # Le contrôleur Stimulus refuse déjà d'envoyer (lib/autosave_guard.js), et
  # c'est la première ligne de défense. Celle-ci est la seconde, et elle est ici
  # plutôt qu'au contrôleur HTTP pour la raison habituelle (#876, règle spine) :
  # l'écran, l'API et la console écrivent par le MÊME modèle, et une garde de
  # contrôleur se contourne par la porte d'à côté.
  def self.write!(agenda_item:, user:, html:, background: false)
    raise PauseHasNoNote if agenda_item.pause?

    note = find_or_initialize_by(agenda_item_id: agenda_item.id)
    return note if note.persisted? && background && vide?(html) && note.content?

    note.body = html
    note.last_author = user
    note.save!
    note
  rescue ActiveRecord::RecordNotUnique
    # Deux autosaves qui se croisent à la première écriture : l'unicité de la
    # base tranche, on rejoue sur la ligne gagnante (patron `MeetingNote`).
    retry
  end

  # « Ce HTML ne dit rien » — la même question que `content?`, posée sur du HTML
  # brut avant qu'ActionText ne le range. `<div><br></div>` est du vide habillé.
  def self.vide?(html)
    ActionText::Content.new(html.to_s).to_plain_text.strip.empty?
  end

  private

  # Une pause n'a pas de note. La garde est doublée (`write!` lève tôt, la
  # validation tient la porte de la console et des imports) parce que les deux
  # portes sont réelles.
  def pas_sur_une_pause
    errors.add(:agenda_item, :invalid) if agenda_item&.pause?
  end

  # ISC-1437 (2026-09-21) — le TEXTE lui-même ne se diffuse plus par Turbo : il
  # vit dans le document Yjs (`CollabDocChannel`), chaque éditeur le tient. Ce
  # qui se rejoue ici, c'est ce qui DÉRIVE de la copie HTML : la ligne de l'ODJ
  # (extrait + pastille), le bandeau et le mur — une seule porte, celle de
  # l'ordre du jour, plutôt qu'un troisième chemin de diffusion à tenir en phase.
  def diffuser
    AgendaItem.diffuser(agenda_item.schedule_entry)
  end

  # ISC-1072 (#1170) — le projet dont l'appartenance gouverne cette écriture.
  def projet_garde_ecriture = agenda_item&.schedule_entry&.bucket
end
