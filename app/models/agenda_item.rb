# ISC-811 (T2 Réunions, #997) — un item de l'ordre du jour d'un événement : un
# POINT (titre, porteur optionnel, durée optionnelle) ou une PAUSE (D10 : durée,
# jamais de porteur, titre optionnel — « Pause » par défaut). L'ordre vit dans
# `position` ; le drag ne fait que la réécrire.
#
# ── La garde AU MODÈLE (D2) ──────────────────────────────────────────────────
# L'ODJ appartient aux ORGANISATEURS de l'événement, avant ET pendant. La règle
# vit ICI et pas au contrôleur — règle spine (#876, mémoire « Spine invariants
# au niveau modèle ») : l'écran, l'API et la console écrivent tous par le même
# modèle, et un guard de contrôleur se contourne par la porte d'à côté. Toute
# écriture (create/update/destroy, donc aussi le réordonnancement) vérifie que
# `Current.user` organise ; sinon `AgendaItem::NotOrganizer`. Hors requête
# (console, import, seed, job : `Current.user` nul), la garde s'efface — même
# régime que `BodyMentions`/`Assigning`, le contexte système n'est pas un
# visiteur à refouler.
class AgendaItem < ApplicationRecord
  # ISC-1072 (#1170) — « aucune action qui crée des données sur le projet ».
  # Cette annexe hors-spine vit dans un projet comme le reste : elle passe donc
  # par la même garde, et un lecteur non membre s'y voit refuser au MODÈLE.
  include ProjectWriteGuarded

  # L'exception DÉDIÉE : l'API la traduit en 403 `organizers_only`, l'écran en
  # `head :forbidden` — un refus nommé, jamais un `invalid` fourre-tout.
  class NotOrganizer < StandardError; end

  KINDS = %w[point pause].freeze

  # ISC-1060 (#1168) — une PAUSE ne se marque pas traitée : on ne « traite » pas
  # un café. L'appel est une erreur de programme, pas un refus de droit — d'où
  # `ArgumentError` et non `NotOrganizer` : l'écran ne rend même pas l'affordance.
  PAUSE_NON_COUVRABLE = "une pause ne se marque pas traitée"

  belongs_to :schedule_entry
  belongs_to :owner, class_name: "User", optional: true
  belongs_to :covered_by, class_name: "User", optional: true
  # ISC-1064 (#1169) — LA note du point : partagée, une seule, créée
  # implicitement à la première écriture (`AgendaNote.write!`). Supprimer un
  # point emporte sa note — la FK le fait déjà en base (`on_delete: :cascade`),
  # `dependent: :destroy` s'y ajoute pour que le rich text ActionText parte avec
  # elle plutôt que de rester orphelin.
  has_one :note, class_name: "AgendaNote", dependent: :destroy
  # Michael, 2026-12-17 : les slides du point, partagées pendant la réunion.
  has_one :slide_deck, class_name: "AgendaSlideDeck", dependent: :destroy

  # ── LE DESCRIPTIF (#1254) — ce qu'on écrit À LA PRÉPARATION ────────────────
  # Michael, 2026-09-16 : « pouvoir ajouter un court descriptif de chaque point.
  # Le descriptif est affiché sous le point de l'ordre du jour ».
  #
  # Ce n'est PAS la note du point (`AgendaNote`), et les deux ne se confondent
  # jamais : la NOTE est écrite PENDANT, par le scribe, dans une modale, sans
  # garde organisateur ; le DESCRIPTIF est écrit AVANT, par les organisateurs,
  # et se lit SANS RIEN OUVRIR — c'est le « de quoi on va parler », posé sous le
  # titre. Deux surfaces, deux moments, deux gardes (celui-ci suit la garde
  # organisateur de l'item, elle ne se réécrit pas).
  #
  # Aucune migration : ActionText range le corps dans `action_text_rich_texts`.
  # `dependent: :destroy` vient avec `has_rich_text` — supprimer un point emporte
  # donc son descriptif, un test le CONSTATE plutôt que de le supposer.
  has_rich_text :description

  validates :kind, inclusion: { in: KINDS }
  # Un point sans titre n'est pas un point ; une pause se passe de titre (elle
  # s'affiche « Pause » par défaut, cf. `display_title`).
  validates :title, presence: true, if: :point?
  validates :duration_minutes, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validate :pause_sans_porteur
  validate :pause_sans_descriptif
  validate :porteur_recevable

  scope :ordered, -> { order(:position, :id) }
  scope :covered, -> { where.not(covered_at: nil) }
  scope :uncovered, -> { where(covered_at: nil) }

  # ISC-1260 (#1255) — LA GARDE DU MODE RÉUNION, à côté de celle des
  # organisateurs et jamais à sa place : elle S'AJOUTE. Elle est posée AVANT,
  # parce qu'elle est plus fondamentale — la question « qui organise » ne se
  # pose pas sur un ordre du jour qui ne devrait pas exister.
  #
  # Contrairement à `garde_organisateur!`, elle NE S'EFFACE PAS hors requête :
  # la console, un job ou un import n'ont pas plus de raison qu'un humain
  # d'écrire l'ordre du jour d'une journée de plantation — et c'est justement ce
  # que le test « refus PAR LA CONSOLE » d'ISC-1260 exige.
  before_save :garde_mode_reunion!
  before_destroy :garde_mode_reunion!
  before_save :garde_organisateur!
  before_destroy :garde_organisateur!
  # T3 (ISC-828) — supprimer le point COURANT libère la fiche : la FK est déjà
  # nullifiée par la base (on_delete), mais `current_agenda_item_since` resterait
  # orphelin et l'objet en mémoire mentirait. On nettoie les deux d'un geste.
  after_destroy :liberer_point_courant
  # #1254 — vider le descriptif le DÉTRUIT (voir `description=`). L'objet détruit
  # reste dans le cache d'association et continuerait de répondre à
  # `description?` : on oublie la cible, sans jamais la recharger pour rien.
  after_save :oublier_descriptif_detruit

  # ── Live (D6, record-level) ────────────────────────────────────────────────
  # Toute mutation rejoue la SECTION ENTIÈRE (liste + total) chez tous les
  # abonnés de la page : c'est ce qui rend le total « recalculé d'office » vrai
  # chez tout le monde, pas seulement chez l'acteur. Le HTML diffusé est
  # rendu UNE FOIS pour tous (hors requête, `Current.user` nul) : il est donc
  # user-agnostique par construction — les affordances d'édition y figurent
  # mais ne se RÉVÈLENT que sous un wrapper `[data-agenda-editable="true"]`,
  # posé par le rendu de page PAR UTILISATEUR (voir `_section.html.erb`).
  # UNE déclaration combinée, pas trois `after_*_commit :diffuser_odj` : les
  # callbacks se dédupliquent par filtre, et trois macros sur le même symbole ne
  # gardent que la DERNIÈRE (mesuré : create et update ne diffusaient plus rien).
  after_commit :diffuser_odj, on: [ :create, :update, :destroy ]

  def point? = kind == "point"
  def pause? = kind == "pause"

  # Une pause sans titre se lit « Pause » — le titre n'est requis que d'un point.
  def display_title = pause? ? title.presence || I18n.t("agenda.pause_defaut") : title

  # ISC-1065 (#1169) — « ce point a-t-il été documenté ? », lu par la ligne de
  # l'ODJ (pastille + extrait), par le mur et par l'API. Une note existante mais
  # VIDE ne compte pas : ActionText garde un `<div>` dès qu'on a ouvert
  # l'éditeur, et une pastille qui s'allume parce que quelqu'un a ouvert la
  # modale sans rien écrire serait un mensonge.
  def note? = note&.content? || false

  def note_excerpt = note? ? note.excerpt : nil

  # ── Le descriptif, ses trois lectures (#1254) ──────────────────────────────
  #
  # « Le descriptif dit-il quelque chose ? » — un rich text vide n'est PAS nil :
  # ActionText garde un nœud dès qu'un éditeur a été rendu (`<div><br></div>`,
  # `<p><br></p>` selon l'éditeur), et le formulaire d'ajout en porte un même
  # REPLIÉ. Même forme que `AgendaNote#content?`.
  #
  # On interroge `rich_text_description` et non `description` : le lecteur
  # généré par `has_rich_text` CONSTRUIT l'enregistrement quand il manque, et
  # un prédicat n'a pas à laisser derrière lui un rich text vide que le prochain
  # `save` persisterait.
  def description? = rich_text_description.present? && rich_text_description.to_plain_text.strip.present?

  def description_text = rich_text_description&.to_plain_text.to_s.strip

  def description_html = description? ? rich_text_description.body.to_html : ""

  # L'UNIQUE porte d'écriture du descriptif. Le setter d'ActionText ne connaît
  # que la vacuité de la CHAÎNE : `<p><br></p>`, ce que Lexxy envoie quand on n'a
  # rien tapé, est « présent » pour lui — un rich text vide naîtrait donc pour
  # CHAQUE point créé, l'éditeur étant dans le formulaire même replié. On tranche
  # ici, au modèle, pour les trois portes (écran, API, console) :
  #   • du vide habillé ne crée RIEN ;
  #   • vider un descriptif existant le SUPPRIME (`mark_for_destruction`, joué
  #     par l'autosave de l'association au `save` du point) — vider est un geste
  #     humain explicite, et il n'y a pas d'autosave de fond ici à s'en méfier.
  def description=(html)
    if self.class.descriptif_vide?(html)
      return if rich_text_description.blank?
      rich_text_description.body = html
      rich_text_description.mark_for_destruction
    else
      description.body = html
    end
  end

  # « Ce HTML ne dit rien » — la même question que `description?`, posée sur du
  # HTML brut avant qu'ActionText ne le range (patron `AgendaNote.vide?`).
  def self.descriptif_vide?(html)
    ActionText::Content.new(html.to_s).to_plain_text.strip.empty?
  end

  # ── « Traité », un état DU POINT (ISC-1060→1063, #1168) ─────────────────────
  # Avant cette tranche, l'avancement de l'ODJ était entièrement POSITIONNEL :
  # un seul curseur (`current_agenda_item_id`), et « déjà passé » se dérivait de
  # la position face à lui. Un ordre du jour dont trois points avaient été réglés
  # au café se lisait donc à la fin comme si on les avait oubliés — la seule
  # façon de dépasser un point était d'y passer.
  #
  # Désormais l'état vit SUR LE POINT et le curseur ne le porte plus : marquer
  # traité un point qu'on n'a pas abordé ne déplace RIEN (c'est tout l'objet de
  # la demande de Michael, 2026-09-09). Le curseur, lui, apprend à sauter les
  # points déjà traités quand il avance.
  def covered? = covered_at.present?

  # Le point a-t-il été, un jour, le point COURANT ? Fait du passé, jamais effacé
  # (ni par `uncover!`, ni par un nouveau passage) : c'est lui qui permet au
  # compte rendu de distinguer un point traité EN SÉANCE d'un point traité HORS
  # SÉANCE, que le curseur seul ne saurait pas dire.
  def addressed? = addressed_at.present?

  # L'état LISIBLE d'un point, en quatre cas exclusifs. L'ordre des questions est
  # l'ordre de lecture de l'écran : le point courant prime sur tout (il porte son
  # habit même s'il a déjà été traité une fois), puis « traité », puis la pause
  # (qui n'est ni traitée ni à traiter — elle se vit), et enfin « à traiter ».
  def state
    return :current if id.present? && schedule_entry&.current_agenda_item_id == id
    return :covered if covered?
    return :pause if pause?

    :pending
  end

  # MARQUER TRAITÉ. Deux chemins, un seul geste :
  # • sur un point qui n'est PAS le point courant — on ne touche ni
  #   `current_agenda_item_id` ni `current_agenda_item_since`. C'est LE cœur de
  #   la demande : un point réglé au café se solde sans déplacer la réunion.
  # • sur le point COURANT — le geste vaut « Terminer ce point » : le point est
  #   marqué traité ET le curseur avance au premier point NON TRAITÉ en aval
  #   (et non plus mécaniquement au suivant par position), ou se libère au bout.
  #
  # La garde est celle de tout l'ODJ (D2, règle spine) : seuls les organisateurs.
  # Elle est posée ICI avec l'utilisateur REÇU — `garde_organisateur!` (before_save)
  # la rejouera sur `Current.user`, mais un appel hors requête ne doit pas pour
  # autant ouvrir la porte à n'importe quel `user`.
  def cover!(user)
    raise ArgumentError, PAUSE_NON_COUVRABLE if pause?

    garde_utilisateur!(user)
    etait_courant = schedule_entry.current_agenda_item_id == id
    transaction do
      # Une seule diffusion quand le curseur bouge aussi : `move_to_agenda_item!`
      # rejoue déjà la section entière pour tout le monde (D6).
      skip_broadcast! if etait_courant
      update!(covered_at: Time.current, covered_by: user)
      schedule_entry.advance_to_next_uncovered!(user) if etait_courant
    end
    self
  end

  # CONFIRMER LA FIN D'UNE PAUSE (Michael, 2026-12-17, vue réunion) : une pause
  # ne se « traite » pas, mais elle se TERMINE, et seulement quand quelqu'un le
  # confirme (jamais à l'horloge). Confirmée, elle rejoint les points traités
  # dans la zone « Terminés » de l'ordre du jour et le curseur avance. Même
  # garde que `cover!` ; les compteurs de points (`agenda_covered_count`, le
  # compte rendu) filtrent déjà sur `kind: "point"`.
  def confirm_pause!(user)
    raise ArgumentError, "seule une pause se confirme" unless pause?

    garde_utilisateur!(user)
    etait_courant = schedule_entry.current_agenda_item_id == id
    transaction do
      skip_broadcast! if etait_courant
      update!(covered_at: Time.current, covered_by: user)
      schedule_entry.advance_to_next_uncovered!(user) if etait_courant
    end
    self
  end

  # ── REPORTER UN POINT NON TRAITÉ (Weekly Academy, Michael 2026-12-16) ──────
  # « Un point non terminé peut partir à la réunion suivante. » Il y part comme
  # une PROPOSITION, jamais comme un point de son ordre du jour : l'ordre du jour
  # de la prochaine réunion appartient à SES organisateurs (D2), qui l'acceptent
  # ou non, exactement comme une proposition reportée (`AgendaProposal#postpone!`).
  # Le point reste ici, non traité, et se lit « Reporté au … ».
  #
  # Autorité : organiser CETTE réunion (celle qu'on quitte), comme le report
  # d'une proposition ; la cible est celle de `postpone_target`, bornée à ce que
  # `user` voit. Le dépôt dans la cible se fait donc hors garde de dépôt
  # (`Current.user` effacé le temps de l'écriture) : la garde de dépôt demande
  # d'être participant de la cible, ce que le report d'une proposition existante
  # ne demande pas non plus. Rejouer le geste ne crée pas de doublon.
  def postpone!(user)
    raise ArgumentError, PAUSE_NON_COUVRABLE if pause?

    garde_utilisateur!(user)
    raise NotOrganizer unless schedule_entry.organized_by?(user)

    cible = schedule_entry.postpone_target(user)
    raise AgendaProposal::NoNextMeeting, schedule_entry.meeting_type unless cible

    existante = postponed_proposal
    return existante if existante

    Current.set(user: nil) do
      AgendaProposal.create!(
        schedule_entry: cible, author: user, postponed_from: schedule_entry, postponed_at: Time.current,
        title: display_title.to_s.truncate(AgendaProposal::TITLE_MAX),
        description: description_text.presence&.truncate(AgendaProposal::DESCRIPTION_MAX)
      )
    end
  end

  # La proposition née du report de ce point, s'il a été reporté.
  def postponed_proposal
    AgendaProposal.where(postponed_from_id: schedule_entry_id, title: display_title.to_s.truncate(AgendaProposal::TITLE_MAX))
                  .order(:id).last
  end

  # DÉ-MARQUER. Réversible, et sans jamais toucher au curseur : rouvrir un point
  # ne rouvre pas la réunion dessus (pour ça, « Passer à ce point »).
  def uncover!(user)
    garde_utilisateur!(user)
    update!(covered_at: nil, covered_by: nil)
    self
  end

  # Le curseur vient de se poser sur ce point : on en garde la trace (pour le
  # compte rendu) et on le DÉ-MARQUE — un point en cours n'est pas un point
  # traité, et on y revient justement parce qu'il rouvre. Appelé par
  # `ScheduleEntry#move_to_agenda_item!`, qui diffuse pour deux.
  def mark_addressed!
    skip_broadcast!
    update!(covered_at: nil, covered_by: nil, addressed_at: addressed_at || Time.current)
  end

  # Le réordonnancement d'un coup — appelé par l'écran (drag) ET par l'API, sur
  # l'ordre complet relu du DOM/du client, jamais deviné. Chaque `update!` passe
  # la garde du modèle ; les diffusions unitaires sont tues au profit d'UNE
  # diffusion finale (N replaces identiques n'apprendraient rien de plus).
  def self.reorder!(schedule_entry, entries)
    items = []
    transaction do
      entries.each do |e|
        item = schedule_entry.agenda_items.find(e[:id].to_i)
        item.skip_broadcast!
        item.update!(position: e[:position].to_i)
        items << item
      end
    end
    diffuser(schedule_entry) if items.any?
    items
  end

  # Rejoue la section ODJ (liste + total) chez tous les abonnés de la page.
  # `update` et pas `replace` : le partial ne ré-émet pas le div porteur de
  # l'id — un `replace` l'aurait retiré du DOM à la première diffusion, et
  # toutes les suivantes seraient tombées dans le vide (mesuré au navigateur).
  def self.diffuser(schedule_entry)
    Turbo::StreamsChannel.broadcast_update_to(
      [ schedule_entry, :agenda ],
      target: ActionView::RecordIdentifier.dom_id(schedule_entry, :agenda_stream),
      partial: "schedule_entries/agenda_items/stream",
      locals: { entry: schedule_entry }
    )
    # T3 (ISC-828) — le bandeau « Point 3 sur 5 — … » se dérive du même état :
    # une seule porte de diffusion, deux flux — la section sur [entry, :agenda],
    # le fragment du bandeau sur [entry, :meeting] (le flux de la page réunion,
    # absent tant que la réunion n'a pas commencé — et les tests de l'ODJ
    # comptent les diffusions du flux :agenda, qui reste à UNE par mutation).
    # Hors réunion, la cible n'existe pas dans le DOM : l'update tombe dans le
    # vide, et c'est très bien.
    Turbo::StreamsChannel.broadcast_update_to(
      [ schedule_entry, :meeting ],
      target: ActionView::RecordIdentifier.dom_id(schedule_entry, :meeting_pulse),
      partial: "schedule_entries/meeting_pulse",
      locals: { entry: schedule_entry }
    )
    # T10 (ISC-830) — et le MUR, sur son propre flux : le mode projection suit
    # l'avancement sans que personne ne touche l'écran de la salle.
    schedule_entry.broadcast_projection!
    # v2 — la page React relit la réunion (point courant, points traités, ODJ).
    schedule_entry.broadcast_meeting_live!
  end

  def skip_broadcast! = @skip_broadcast = true

  private

  def garde_organisateur!
    return if Current.user.nil?
    raise NotOrganizer unless schedule_entry&.agenda_editable_by?(Current.user)
  end

  # ISC-1260 (#1255) — `ScheduleEntry::NotAMeeting`, levé par l'événement
  # lui-même : la règle est écrite UNE fois (`ScheduleEntry#ensure_meeting!`),
  # jamais recopiée ici.
  def garde_mode_reunion! = schedule_entry&.ensure_meeting!

  # La même garde, sur un utilisateur REÇU en argument plutôt que sur le contexte
  # ambiant — les gestes « traité / à traiter » nomment leur auteur (c'est lui
  # qu'on écrit dans `covered_by`), la question « a-t-il le droit ? » porte donc
  # sur lui. Même exception dédiée, même 403 `organizers_only` à l'arrivée.
  def garde_utilisateur!(user)
    raise NotOrganizer unless user && schedule_entry&.agenda_editable_by?(user)
  end

  # D10 — une pause n'a jamais de porteur : on ne « porte » pas un café collectif.
  def pause_sans_porteur
    errors.add(:owner, :present) if pause? && owner_id.present?
  end

  # #1254, même patron et même raison — on ne décrit pas un café, comme on ne le
  # porte pas et comme on ne le documente pas. Au MODÈLE (règle spine #876) :
  # l'écran, l'API et la console écrivent par la même porte.
  def pause_sans_descriptif
    errors.add(:description, :present) if pause? && description?
  end

  def oublier_descriptif_detruit
    assoc = association(:rich_text_description)
    assoc.reset if assoc.loaded? && assoc.target&.destroyed?
  end

  # #876, même porte que les organisateurs : le porteur d'un point est un HUMAIN
  # DU HUB de l'événement — un id forgé d'un autre hub, ou Nova, est refusé au
  # modèle, pas seulement par la liste que l'écran a bien voulu proposer.
  def porteur_recevable
    return if owner_id.blank?
    errors.add(:owner, :invalid) unless schedule_entry&.designatable_ids([ owner_id ])&.include?(owner_id)
  end

  def diffuser_odj
    return if @skip_broadcast
    self.class.diffuser(schedule_entry)
  end

  def liberer_point_courant
    entry = schedule_entry
    return unless entry && entry.current_agenda_item_id == id

    entry.update_columns(current_agenda_item_id: nil, current_agenda_item_since: nil)
    entry.association(:current_agenda_item).reset
  end

  # ISC-1072 (#1170) — le projet dont l'appartenance gouverne cette écriture.
  def projet_garde_ecriture = schedule_entry&.bucket
end
