# T4 Réunions (ISC-812, #997) — la note de réunion PAR PERSONNE (D7). Une seule
# note par (événement × personne), du rich text Lexxy, créée implicitement à la
# première écriture. Il n'y a AUCUN conflit d'édition par construction : chacun
# n'écrit que la sienne, et les autres la reçoivent en LECTURE, en direct, par
# remplacements Turbo record-level (D6 — jamais de caractère-par-caractère,
# Lexxy 0.9.31 n'a aucune co-édition).
#
# ── La garde AU MODÈLE ───────────────────────────────────────────────────────
# Seul l'AUTEUR écrit sa note. La règle vit ICI et pas au contrôleur — règle
# spine (#876, mémoire « Spine invariants au niveau modèle ») : l'écran, l'API
# et la console écrivent tous par le même modèle, et un guard de contrôleur se
# contourne par la porte d'à côté. Hors requête (console, import, job :
# `Current.user` nul), la garde s'efface — même régime qu'`AgendaItem`. La
# LECTURE, elle, est ouverte à quiconque a accès à l'événement : c'est le
# scoping des contrôleurs (visible_recordings) qui la borne, pas ce modèle.
class MeetingNote < ApplicationRecord
  # ISC-1072 (#1170) — « aucune action qui crée des données sur le projet ».
  # Cette annexe hors-spine vit dans un projet comme le reste : elle passe donc
  # par la même garde, et un lecteur non membre s'y voit refuser au MODÈLE.
  include ProjectWriteGuarded

  # L'exception DÉDIÉE : l'API la traduit en 403 `author_only`, l'écran en
  # `head :forbidden` — un refus nommé, jamais un `invalid` fourre-tout.
  class NotAuthor < StandardError; end

  belongs_to :schedule_entry
  belongs_to :user
  has_rich_text :body

  validates :user_id, uniqueness: { scope: :schedule_entry_id }

  before_save :garde_auteur!
  before_destroy :garde_auteur!

  # ISC-1093 (#1173) — CEINTURE ET BRETELLES. Le garde-fou qui compte vit au
  # navigateur (`autosave_guard.js`) : c'est lui qui refuse d'envoyer un corps
  # vide depuis une sauvegarde de fond. Celui-ci ne refuse RIEN — vider sa note
  # reste un geste légitime, et un modèle qui l'interdirait ferait un défaut de
  # plus. Il LAISSE UNE TRACE : si un cas résiduel passait encore, il se verrait
  # dans les logs de production au lieu de disparaître comme la première fois.
  before_update :journaliser_le_vidage

  # ── Live (D6, record-level) ────────────────────────────────────────────────
  # Chaque sauvegarde rejoue chez tous les abonnés de la page :
  #   • la liste « Autres prises de notes » (cible entry) — la personne
  #     apparaît, son horodatage et son extrait se rafraîchissent ;
  #   • le corps de SA modale (cible note) — une modale ouverte chez un lecteur
  #     se met à jour sans qu'il touche à rien.
  # À la création s'ajoute la MODALE elle-même, appendue au conteneur : les
  # pages ouvertes avant la première écriture de quelqu'un reçoivent ainsi le
  # dialog qui manquait à leur DOM. Le HTML diffusé est rendu hors requête
  # (`Current.user` nul) : il est user-agnostique par construction — c'est le
  # wrapper par utilisateur (`_section`) qui masque sa propre ligne.
  after_create_commit :diffuser_creation
  after_update_commit :diffuser_mise_a_jour

  # « La note dit-elle quelque chose ? » — un rich text vide n'est pas nil :
  # ActionText garde un `<div>` vide dès qu'on a ouvert l'éditeur sans rien
  # écrire (même piège que `ScheduleEntry#minutes?`).
  def content? = body.present? && body.to_plain_text.strip.present?

  # Le prénom porte les libellés du mockup (« Notes de Maëlle »).
  def author_first_name = user.display_name.split(" ").first

  def self.diffuser_liste(entry)
    Turbo::StreamsChannel.broadcast_update_to(
      [ entry, :notes ],
      target: ActionView::RecordIdentifier.dom_id(entry, :meeting_notes_list),
      partial: "schedule_entries/meeting_notes/list",
      locals: { entry: entry }
    )
  end

  private

  def garde_auteur!
    return if Current.user.nil?
    raise NotAuthor unless user_id == Current.user.id
  end

  # ISC-1093 (#1173) — « cette écriture remplace-t-elle un texte par du vide ? ».
  # On lit la bascule sur l'enregistrement ActionText lui-même : c'est LUI qui
  # porte le corps, et sa piste de modifications dit ce qu'il y avait avant.
  # Niveau `info` et pas `warn` : ce n'est pas une anomalie en soi — c'est une
  # trace, et c'est la trace qui a manqué le 2026-09-09.
  def journaliser_le_vidage
    riche = body
    return if riche.nil? || riche.new_record? || !riche.body_changed?
    return if vide?(riche.body_was) || !vide?(riche.body)

    Rails.logger.info(
      "[MeetingNote] corps vidé — note #{id} · événement #{schedule_entry_id} · auteur #{user_id} · " \
      "acteur #{Current.user&.id || 'hors requête'}"
    )
  end

  def vide?(contenu) = contenu.blank? || contenu.to_plain_text.strip.empty?

  def diffuser_creation
    self.class.diffuser_liste(schedule_entry)
    Turbo::StreamsChannel.broadcast_append_to(
      [ schedule_entry, :notes ],
      target: ActionView::RecordIdentifier.dom_id(schedule_entry, :meeting_note_modals),
      partial: "schedule_entries/meeting_notes/modal",
      locals: { note: self }
    )
  end

  def diffuser_mise_a_jour
    self.class.diffuser_liste(schedule_entry)
    Turbo::StreamsChannel.broadcast_update_to(
      [ schedule_entry, :notes ],
      target: ActionView::RecordIdentifier.dom_id(self, :modal_body),
      partial: "schedule_entries/meeting_notes/modal_body",
      locals: { note: self }
    )
  end

  # ISC-1072 (#1170) — le projet dont l'appartenance gouverne cette écriture.
  def projet_garde_ecriture = schedule_entry&.bucket
end
