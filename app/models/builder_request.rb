# ISC-1132 (#1181) — UNE DEMANDE D'ÉVOLUTION DE TERRANOVA.
#
# C'est un RECORDABLE de la spine, pas une architecture parallèle (décision D2,
# 2026-09-09). Tout ce qui fait la vie d'un élément chez nous — commentaires,
# @mentions, boosts, favoris, abonnements, activité, corbeille, recherche, API
# polymorphe — est hérité du `Recording` qui la porte, sans une ligne écrite ici.
# Ce fichier ne contient donc QUE ce qu'une demande ajoute : son type, son
# statut, le contexte de sa capture, et les gardes d'écriture.
#
# Le TITRE vit sur le `Recording` (comme pour tout recordable) ; la description
# et les notes internes sont des rich texts ActionText.
class BuilderRequest < ApplicationRecord
  include Recordable

  # 🐛 Bug · 🎯 Besoin · 💡 Idée · ❓ Question (D2). Les libellés et les emojis
  # vivent dans `config/locales/fr.yml` (`builder.kinds.*`), jamais ici.
  KINDS = %w[bug need idea question].freeze

  # D6 — peu de statuts, en français à l'écran. Dans B1 le statut est TOUJOURS
  # `new` : les transitions arrivent avec B4, et personne ne peut en changer.
  STATUSES = %w[new considering planned in_progress delivered declined merged].freeze

  # « Résolu pour toi ? » (B4) — la réponse de l'auteur.
  AUTHOR_RESOLUTIONS = %w[confirmed rejected].freeze

  # Le contexte de capture est un CONSTAT au moment du dépôt : d'où partait la
  # personne, sur quel appareil. Le laisser modifiable en ferait une déclaration,
  # qu'on pourrait retoucher pour se donner raison — et l'API le pose déjà à la
  # création seulement (ISC-1137).
  attr_readonly :page_url, :route, :screen, :interface, :origin_hub_id, :user_agent, :viewport

  # ISC-1145 (#1182) — LE MODE IMPORT, NOMMÉ.
  #
  # L'import Tally rejoue vingt-deux retours de fin août. Tout ce que la spine
  # fait normalement « au moment où quelqu'un écrit » — prévenir, scanner,
  # dater d'aujourd'hui — serait faux ici : la demande n'est pas en train
  # d'arriver, elle est en train d'être RETROUVÉE.
  #
  # La plupart de ces gestes se taisent déjà d'eux-mêmes sans `Current.user`
  # (c'est la règle « pas d'acteur, pas de politique d'acteur » de
  # `ProjectWriteGuarded` et `BodyMentions`). Reste la synchro de références,
  # qui, elle, ne demande l'avis de personne : ce drapeau la coupe. Il est
  # transitoire — jamais en base, jamais lu ailleurs qu'ici.
  attr_accessor :importing

  # La description, pièces jointes comprises (ActionText).
  has_rich_text :body
  # La seule zone réservée aux bâtisseurs de tout le Builder (spec : « jamais un
  # fil parallèle »). Rendue en B3 ; le champ existe dès maintenant parce que le
  # serializer le masque déjà aux jetons sans grant.
  has_rich_text :builder_notes

  belongs_to :origin_hub, class_name: "Hub", optional: true
  belongs_to :merged_into, class_name: "BuilderRequest", optional: true

  # ISC-1147 (#1183) — LES VOIX. `votes_count` est tenu par le counter cache de
  # `BuilderVote` ; `dependent: :destroy` parce qu'une demande détruite n'a plus
  # de voix à porter (la corbeille, elle, ne détruit rien — elle marque).
  has_many :votes, class_name: "BuilderVote", dependent: :destroy
  has_many :voters, through: :votes, source: :user

  # ISC-1150 — LES ÉTIQUETTES, par une jointure dédiée (pas de tagging polymorphe).
  has_many :builder_request_tags, dependent: :destroy
  has_many :tags, through: :builder_request_tags

  # ISC-1151 — « Aussi demandé via » : les doublons absorbés par celle-ci.
  has_many :duplicates, class_name: "BuilderRequest", foreign_key: :merged_into_id,
           inverse_of: :merged_into, dependent: :nullify

  # ── ISC-1167 (#1185) — NOVA LIT CE QUI ARRIVE ───────────────────────────────
  #
  # `after_create_commit` et pas `after_create` : le job va relire la demande
  # depuis la base, dans un autre processus. Enfilé avant le commit, il
  # trouverait une ligne qui n'existe pas encore.
  #
  # TROIS EXCLUSIONS, et chacune évite un accusé de réception FAUX :
  #   • l'import (B2) rejoue des retours d'août — remercier quelqu'un six
  #     semaines plus tard pour un message qu'il a déjà oublié n'est pas un
  #     accueil, c'est un bug ;
  #   • une demande créée par une IA (c'est Nova elle-même, via son outil
  #     `create_builder_request`) — elle ne s'accuse pas réception à elle-même ;
  #   • une demande qui arrive DÉJÀ triée (`triaged_at` posé) — même raison,
  #     écrite au niveau de la donnée plutôt qu'au niveau de l'appelant.
  #
  # LE DÉLAI est le point non évident : la description arrive dans un SECOND
  # écrit (`demande.update!(body:)` après `Recording.compose!`, côté contrôleur
  # comme côté API). Enfilé sans attendre, le job pouvait lire une demande sans
  # son corps et accuser réception d'un titre nu.
  DELAI_DE_TRIAGE = 10.seconds

  after_create_commit :enfiler_le_triage

  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :author_resolution, inclusion: { in: AUTHOR_RESOLUTIONS }, allow_nil: true
  # Un refus SANS raison n'est pas un refus, c'est un silence administratif ; et
  # une raison sur une demande qui n'est pas refusée ne veut rien dire. D'où le
  # « si et seulement si ».
  validate :declined_reason_iff_declined
  validate :merged_into_is_another_request

  # Une demande n'est jamais fusionnée dans elle-même, ni refusée sans motif :
  # les gardes sont au MODÈLE, donc l'API et la console les rencontrent aussi.
  NotEditable = Class.new(StandardError)
  # ISC-1147 — on ne vote pas pour soi : la voix dit « moi aussi », et l'auteur
  # a déjà dit « moi ». Refusé AU MODÈLE, donc l'API et la console le rencontrent.
  OwnRequest = Class.new(StandardError)
  # ISC-1150/1151 — étiqueter et fusionner sont des gestes de BÂTISSEUR (D7).
  NotABuilder = Class.new(StandardError)
  # ISC-1151 — les quatre refus de la fusion, sous un seul nom : la raison
  # voyage dans le message, le code reste unique pour l'API.
  CannotMerge = Class.new(StandardError)

  def declined? = status == "declined"

  # Le seul callback de la spine qui ne se tait pas tout seul en l'absence
  # d'acteur : un import n'a pas à réconcilier des références datées
  # d'aujourd'hui pour des corps qui n'en portent aucune.
  # Écrit en forme longue, PAS en méthode endless : `def x = super unless y`
  # applique le `unless` au `def` lui-même (donc au moment de charger la
  # classe), et la méthode n'existe alors jamais. Mesuré — la suite tombait sur
  # « undefined local variable `importing' for class BuilderRequest ».
  def sync_recording_references
    super unless importing
  end

  # ISC-1133 — QUI PEUT ÉCRIRE. Un bâtisseur (grant `builder`) corrige tout ;
  # l'auteur retouche la sienne tant qu'elle est « Nouveau » — après, la demande
  # a été lue, triée, peut-être votée : la réécrire changerait ce sur quoi les
  # autres se sont prononcés.
  def editable_by?(user)
    return false if user.nil?
    return true if user.builder?

    recording&.creator_id == user.id && status == "new"
  end

  # La porte d'écriture, unique : le contrôleur web et l'API l'empruntent tous
  # les deux (règle spine #876 — jamais une garde controller-only).
  def update_by!(user, attrs)
    raise NotEditable unless editable_by?(user)

    attributs = attrs.to_h.symbolize_keys
    titre = attributs.delete(:title)
    transaction do
      recording.update!(title: titre) unless titre.nil?
      update!(attributs) if attributs.any?
    end
    self
  end

  # ── ISC-1168 (#1185) — « ÇA RESSEMBLE À… », EN RUBY ─────────────────────────
  #
  # LE MÊME moteur que le champ de dépôt (B2) et que la modale de fusion (B3) —
  # trois portes, une seule notion de ressemblance. Un second moteur écrit pour
  # Nova aurait proposé d'autres résultats aux mêmes mots, et personne n'aurait
  # su lequel croire.
  #
  # Chaque MOT est une chance de correspondre, pas une condition de plus (`or`
  # entre les relations) : qui écrit « membres du projet » doit retrouver
  # « Impossible de changer les membres », qui ne porte pas « projet ».
  PLAFOND_SIMILAIRES = 5
  # Le seuil de la RECHERCHE : un mot de moins de quatre lettres (« sur »,
  # « pas », « bug ») est dans la moitié des demandes et ne ressemble à rien.
  LONGUEUR_MOT_MINIMALE = 4
  COLONNES_SIMILAIRES = [ "recordings.title", "action_text_rich_texts.body" ].freeze

  def self.mots_cherchables(requete)
    requete.to_s.scan(/[[:alnum:]]+/).select { |mot| mot.length >= LONGUEUR_MOT_MINIMALE }
  end

  # `scope` est une relation de `Recording` — la lentille passe la sienne (celle
  # que `Recording.visible_to` autorise), Nova passe celle du projet builder. La
  # visibilité n'est donc jamais décidée ici.
  def self.similar_in(scope, requete, except: nil, limit: PLAFOND_SIMILAIRES)
    mots = mots_cherchables(requete)
    return Recording.none if mots.empty?

    base = scope.where(recordable_id: BuilderRequest.where.not(status: "merged").select(:id))
    base = base.where.not(id: except) if except.present?
    base = base.joins(<<~SQL.squish)
      INNER JOIN builder_requests ON builder_requests.id = recordings.recordable_id
      LEFT JOIN action_text_rich_texts
        ON action_text_rich_texts.record_type = 'BuilderRequest'
        AND action_text_rich_texts.record_id = recordings.recordable_id
        AND action_text_rich_texts.name = 'body'
    SQL
    # PAS de `distinct` : la jointure au corps rend AU PLUS une ligne par demande
    # (`name = 'body'` est unique par enregistrement), et l'union des mots se
    # fait en OR dans la clause, pas en lignes supplémentaires.
    mots.map { |mot| base.where(*Recording.ilike_unaccent(COLONNES_SIMILAIRES, mot)) }
        .reduce { |gauche, droite| gauche.or(droite) }
        .order("builder_requests.votes_count DESC, recordings.created_at DESC")
        .limit(limit)
  end

  # Les demandes qui ressemblent à CELLE-CI, hors elle-même et hors fusionnées.
  # Rend des `Recording` (c'est eux qui portent le titre et le lien).
  def self.similar_to(request, limit: 10)
    recording = request.respond_to?(:recording) ? request.recording : request
    return Recording.none if recording.nil?

    portee = Recording.active.where(recordable_type: "BuilderRequest", bucket_id: recording.bucket_id)
                      .includes(:creator, :recordable)
    similar_in(portee, "#{recording.title} #{extrait_du_corps(request)}", except: recording.id, limit: limit)
  end

  # Le titre PLUS les premiers mots de la description : deux personnes décrivent
  # rarement la même gêne avec le même titre, alors qu'elles emploient les mêmes
  # mots en la racontant.
  EXTRAIT_POUR_RESSEMBLANCE = 240

  def self.extrait_du_corps(request)
    return "" unless request.respond_to?(:body)

    request.body&.to_plain_text.to_s.strip.truncate(EXTRAIT_POUR_RESSEMBLANCE, omission: "")
  end

  # ── ISC-1167→1169 (#1185) — LA MARGE DES BÂTISSEURS ─────────────────────────
  #
  # Ce que Nova constate sans agir (un doublon possible, un tag qu'elle aurait
  # voulu créer, un type qui lui semble faux) s'écrit dans les notes internes —
  # la SEULE zone réservée du Builder. AJOUTE, ne remplace jamais : les notes
  # appartiennent à l'équipe, et une observation de Nova qui effacerait ce qu'un
  # bâtisseur y a écrit serait pire que pas d'observation du tout.
  def note_interne!(texte)
    return if texte.blank?

    ligne = "<div>#{ERB::Util.html_escape(texte.to_s.strip)}</div>"
    actuelles = builder_notes&.body.to_s
    update!(builder_notes: "#{actuelles}#{ligne}")
  end

  # ── ISC-1174→1179 (#1186) — LA BOUCLE GITHUB, CÔTÉ MODÈLE ───────────────────
  #
  # Les gestes de la fabrication (rédiger, relancer, relayer) sont déclenchés
  # depuis trois portes — l'écran, l'API, la sync horaire. Leurs CONDITIONS
  # vivent donc ici, pas dans un contrôleur : une porte qui a sa propre règle
  # est une porte qui finira par diverger.

  # Les étiquettes du moteur nocturne (`~/code/nightly/README.md`). Le Builder
  # ne les invente pas : il pose celles que le gate GitHub attend, et lit celles
  # que l'agent pose. Nommées ici parce que trois jobs les emploient.
  LABEL_SOURCE = "source:builder".freeze
  LABEL_READY = "agent:ready".freeze
  LABEL_IN_PROGRESS = "agent:in-progress".freeze
  LABEL_DONE = "agent:done".freeze
  LABEL_NEEDS_INFO = "agent:needs-info".freeze
  LABEL_BLOCKED = "agent:blocked".freeze

  # Les événements de la fabrication. Ils servent DE REGISTRE autant que de
  # récit : c'est par eux qu'on sait qu'une question de l'agent attend encore sa
  # réponse, sans ajouter une colonne d'état qui aurait pu mentir.
  EVENT_ISSUE_OPENED = "builder.issue_opened".freeze
  EVENT_QUESTION_RELAYED = "builder.question_relayed".freeze
  EVENT_ANSWER_RELAYED = "builder.answer_relayed".freeze

  # « Rédiger l'issue » n'a de sens qu'ici : planifié, et pas déjà rédigé.
  def issue_draftable? = status == "planned" && github_issue_number.blank?

  # « Relancer la fabrication » : il faut une issue à relancer.
  def resumable? = github_issue_number.present?

  def github_pr_url = github_pr_number.present? ? "#{depot_url}/pull/#{github_pr_number}" : nil

  # ISC-1179 — UNE QUESTION DE L'AGENT ATTEND-ELLE SA RÉPONSE ?
  #
  # Dérivé de l'activité, pas d'un drapeau : le dernier des deux événements
  # « question relayée » / « réponse relayée » dit tout. Un drapeau aurait eu à
  # être remis à zéro par quelqu'un, et ce quelqu'un aurait fini par oublier.
  def question_en_attente?
    return false if recording.nil?

    dernier = recording.events
                       .where(action: [ EVENT_QUESTION_RELAYED, EVENT_ANSWER_RELAYED ])
                       .order(:created_at).last
    dernier&.action == EVENT_QUESTION_RELAYED
  end

  # ISC-1179 — LA RÉPONSE DE L'AUTEUR REPART VERS L'ISSUE, MOT POUR MOT.
  #
  # Appelé par `Recording#comment!` (le seul chemin par lequel un commentaire
  # naît). Trois conditions, et chacune évite un relais faux : une question doit
  # attendre, la personne doit être humaine (sinon la traduction de Nova
  # repartirait vers GitHub), et l'issue doit exister.
  def after_comment(comment)
    return unless github_issue_number.present? && question_en_attente?
    return if comment.creator.nil? || comment.creator.ai?

    BuilderRelayJob.perform_later(id, comment.id)
  end

  # ── ISC-1147 (#1183) — « MOI AUSSI » ────────────────────────────────────────
  #
  # Le geste vit AU MODÈLE, jamais dans le contrôleur : l'écran, l'API et la
  # console franchissent la même porte, et la seconde ne peut pas oublier
  # l'abonnement. C'est l'abonnement qui fait tout le travail — c'est lui qui
  # tiendra la personne au courant en B4, sans qu'elle ait rien à faire.
  #
  # IDEMPOTENT : un second clic (double-tap, requête rejouée) ne lève pas et ne
  # double pas. `find_or_create_by!` fait foi, l'index unique tient derrière.
  def vote!(user)
    raise ArgumentError, "un vote a besoin d'une personne" if user.nil?
    raise OwnRequest if recording&.creator_id == user.id

    vote = votes.find_or_create_by!(user: user)
    # L'abonnement est posé À CHAQUE appel, même quand la voix existait déjà :
    # une personne qui s'était désabonnée puis revote redevient suivie, et un
    # vote importé sans abonnement se rattrape au premier passage.
    recording&.subscribe!(user)
    vote
  end

  # Retirer sa voix GARDE l'abonnement : la personne a peut-être commenté entre
  # temps, et la déshabiter du fil parce qu'elle change d'avis sur le besoin
  # serait une seconde décision qu'elle n'a pas prise. Elle se désabonne depuis
  # la barre permanente, qui est faite pour ça.
  def unvote!(user)
    return false if user.nil?

    votes.where(user: user).destroy_all.any?
  end

  def voted_by?(user) = user.present? && votes.exists?(user: user)

  # Les visages du bloc « Soutiens » (ISC-1153) — les derniers arrivés d'abord.
  def recent_voters(limit = 5)
    votes.includes(:user).order(created_at: :desc).limit(limit).map(&:user)
  end

  # ── ISC-1150 — LES ÉTIQUETTES ───────────────────────────────────────────────
  #
  # Les tags du Builder sont les `Tag` DU HUB PRODUIT : ils sont déjà hub-scopés,
  # et le hub produit est le seul endroit où le vocabulaire du Builder a un sens.
  # Créés à la volée, insensibles à la casse — « Mobile » et « mobile » sont le
  # même tag, sinon la liste des pastilles se met à mentir en trois jours.
  #
  # Rend les noms RÉELLEMENT ajoutés (pas ceux demandés) : l'appelant a besoin de
  # savoir ce qui a bougé, et l'événement d'activité ne doit nommer que ça.
  def tag!(names, by:)
    raise NotABuilder unless by&.builder?

    ajoutes = []
    transaction do
      noms_propres(names).each do |nom|
        tag = tag_du_hub_produit(nom)
        next if builder_request_tags.exists?(tag_id: tag.id)

        builder_request_tags.create!(tag: tag)
        ajoutes << tag.name
      end
    end
    journaliser_les_tags("builder.tagged", ajoutes, by)
    ajoutes
  end

  def untag!(name, by:)
    raise NotABuilder unless by&.builder?

    tag = tags.find { |t| t.name.casecmp?(name.to_s.strip) }
    return [] if tag.nil?

    builder_request_tags.where(tag_id: tag.id).destroy_all
    journaliser_les_tags("builder.untagged", [ tag.name ], by)
    [ tag.name ]
  end

  # Remplace l'ENSEMBLE des tags (la voie de l'API, ISC-1154). Écrite en termes
  # de `tag!`/`untag!` : une troisième écriture des gardes et des événements
  # aurait divergé de la première le jour où l'une des deux change.
  def retag!(names, by:)
    raise NotABuilder unless by&.builder?

    voulus = noms_propres(names)
    actuels = tags.map(&:name)
    (actuels.reject { |nom| voulus.any? { |v| v.casecmp?(nom) } }).each { |nom| untag!(nom, by: by) }
    tag!(voulus, by: by)
    reload.tags.map(&:name)
  end

  # ── ISC-1151 — FUSIONNER DEUX DEMANDES, SANS RIEN PERDRE ────────────────────
  #
  # Ce qui se perdrait si la fusion n'était qu'un changement de statut : les
  # voix (des gens ont dit « moi aussi » sur la doublon) et les abonnements (ils
  # attendent des nouvelles). Les deux REJOIGNENT la maîtresse — l'unicité des
  # voix tient, donc un votant des deux compte une fois.
  #
  # IRRÉVERSIBLE EN V1 : il n'y a pas de défusion, et c'est dit dans la modale
  # de confirmation. C'est aussi pourquoi les quatre refus sont au modèle.
  def merge_into!(master, by:)
    raise NotABuilder unless by&.builder?
    raise CannotMerge, "no_master" if master.nil?
    raise CannotMerge, "self_merge" if master.id == id
    raise CannotMerge, "master_closed" if %w[merged declined].include?(master.status)
    raise CannotMerge, "already_merged" if status == "merged"

    rejointes = 0
    transaction do
      rejointes = transferer_les_voix_vers(master)
      transferer_les_abonnements_vers(master)
      update!(status: "merged", merged_into: master, status_changed_at: Time.current)
      BuilderRequest.reset_counters(id, :votes)
      BuilderRequest.reset_counters(master.id, :votes)
      commenter_la_fusion(master, by, rejointes)
      journaliser_la_fusion(master, by)
      prevenir_les_abonnes_de_la_fusion(master, by)
    end
    self
  end

  # La demande est-elle absorbée ? (le bandeau, l'absence de bouton de vote)
  def merged? = status == "merged"

  # ── ISC-1156 (#1184) — LES TRANSITIONS VIVENT AU MODÈLE ─────────────────────
  #
  # Le graphe est la règle, pas une suggestion d'écran. Écrit ici, il vaut pour
  # le menu de la fiche, pour `PATCH /api/v1/builder/requests/:id/status` et pour
  # la console : trois portes, un seul refus. Un `select` d'écran qui listerait
  # les sept statuts aurait été une seconde vérité, et la première personne à
  # forger un POST l'aurait trouvée.
  #
  # CE QUE LE GRAPHE INTERDIT, ET POURQUOI :
  #   • `new → in_progress` — on ne se met pas au travail sur ce que personne
  #     n'a regardé ; À l'étude ou Planifié disent qu'une décision a eu lieu.
  #   • `delivered → in_progress` — repartir se dit « À l'étude » : la demande a
  #     été annoncée livrée, la rouvrir est une décision, pas une reprise.
  #   • `merged` est TERMINAL et ne s'atteint que par `merge_into!` (B3) : une
  #     demande absorbée n'a plus de vie propre à faire avancer.
  TRANSITIONS = {
    "new" => %w[considering planned declined],
    "considering" => %w[planned declined new],
    "planned" => %w[in_progress considering declined],
    "in_progress" => %w[delivered planned],
    "delivered" => %w[considering],
    "declined" => %w[considering],
    "merged" => []
  }.freeze

  # Un refus SANS motif lisible n'est qu'un « non » administratif. Vingt
  # caractères, c'est le seuil en dessous duquel on n'écrit pas une raison mais
  # une humeur (« pas possible », « non »).
  DECLINED_REASON_MIN = 20

  # Les événements qui racontent le mouvement de la demande. `builder.reopened`
  # y figure parce que la réouverture par l'auteur EST un pas de la frise, même
  # si elle ne passe pas par la garde du grant (ISC-1161).
  STATUS_EVENT_ACTIONS = %w[builder.status_changed builder.reopened].freeze

  # ISC-1156 — la transition demandée n'existe pas dans le graphe. Le message
  # porte `from→to` : l'API le rend tel quel, l'écran le traduit en français.
  TransitionNotAllowed = Class.new(StandardError)
  # ISC-1156 — « Refusé » sans raison, ou avec une raison trop courte.
  ReasonRequired = Class.new(StandardError)
  # ISC-1161 — « Résolu pour toi ? » ne se répond qu'à la première personne.
  NotTheAuthor = Class.new(StandardError)

  def delivered? = status == "delivered"

  # Les transitions ouvertes à CETTE personne depuis le statut courant. Le menu
  # de la fiche s'en sert ; il n'invente donc jamais une entrée que `transition!`
  # refuserait ensuite — un menu qui propose ce qui ne marche pas est pire qu'un
  # menu vide.
  def allowed_transitions(user) = user&.builder? ? TRANSITIONS.fetch(status, []) : []

  # ── LA PORTE UNIQUE DU STATUT ───────────────────────────────────────────────
  #
  # `by` porte le grant `builder` (Nova comprise, elle l'a depuis B1). `note` est
  # le mot pour les gens qui suivent — il part dans le FIL, comme un commentaire
  # signé, parce que c'est le fil qui raconte la demande (D6) : une colonne
  # « dernière note » aurait été un second récit, sans discussion possible.
  #
  # ISC-1176 (#1186) — `note_html` est le mot de livraison de Nova AVEC ses
  # pièces jointes (les captures de la PR, rapatriées en blobs ActiveStorage).
  # Il existe parce que `note` est ÉCHAPPÉ — et il doit l'être : il vient d'un
  # bâtisseur qui tape dans un formulaire. Le corps composé par le code, lui,
  # porte des `<action-text-attachment>` qu'un échappement rendrait littéraux.
  # Les deux voyagent ensemble : `note` reste le texte brut qui part dans
  # l'événement et dans la notification, `note_html` est ce qui s'affiche.
  def transition!(to:, by:, note: nil, reason: nil, note_html: nil)
    raise NotABuilder unless by&.builder?

    cible = to.to_s
    depuis = status
    raise TransitionNotAllowed, "#{depuis}→#{cible}" unless TRANSITIONS.fetch(depuis, []).include?(cible)
    raise ReasonRequired if cible == "declined" && reason.to_s.strip.length < DECLINED_REASON_MIN

    transaction do
      ecrire_le_statut!(cible, reason)
      # Le COMMENTAIRE d'abord, l'événement ensuite : l'événement porte l'id du
      # commentaire, et c'est par lui que les Nouveautés retrouvent le mot de
      # livraison (ISC-1160). Le déduire après coup — « le dernier commentaire de
      # cette personne » — aurait désigné le mauvais dès qu'un bâtisseur répond
      # deux fois de suite.
      commentaire = commenter_le_statut(cible, note, by, note_html)
      recording&.record_event!(actor: by, action: "builder.status_changed",
                               details: { from: depuis, to: cible, note: note.presence,
                                          comment_id: commentaire&.id })
      prevenir_du_suivi(by)
    end
    # ISC-1174 (#1186) — « Planifié » EST le déclencheur de la fabrication. Hors
    # de la transaction : le job va relire la demande depuis un autre processus,
    # et enfilé avant le commit il lirait l'ancien statut.
    enfiler_la_redaction if cible == "planned"
    self
  end

  # Le DERNIER pas qui a mené à ce statut — celui qui dit qui l'a décidé et
  # quand. Sert au bloc « Pourquoi pas » (ISC-1162) et au mot de livraison
  # (ISC-1160) : dans les deux cas on cherche « quand est-on passé à X ».
  def last_transition_to(statut)
    status_history.reverse.find do |event|
      event.details.is_a?(Hash) && event.details["to"] == statut.to_s
    end
  end

  # ISC-1160 — LE MOT DE LIVRAISON : le commentaire posé par la transition vers
  # « Livré », retrouvé par l'id que l'événement a gardé. Nil quand la livraison
  # s'est faite sans un mot (B6 en posera systématiquement un).
  def delivery_comment
    id = last_transition_to("delivered")&.details&.dig("comment_id")
    id.present? ? recording&.comments&.find_by(id: id) : nil
  end

  # La frise (ISC-1156) : les pas de statut, du plus ancien au plus récent.
  # STRICTEMENT les `builder.status_changed` — c'est ce que l'ISC nomme, et c'est
  # ce que le serializer rend.
  def status_history
    return [] unless recording

    recording.events.where(action: "builder.status_changed").order(:created_at).to_a
  end

  # Ce que la frise MONTRE : les pas de statut ET la réouverture par l'auteur.
  # Deux méthodes plutôt qu'un drapeau : `status_history` est un contrat d'API,
  # la frise est un rendu, et les confondre aurait fait bouger l'un en corrigeant
  # l'autre.
  def status_timeline
    return [] unless recording

    recording.events.where(action: STATUS_EVENT_ACTIONS).order(:created_at).to_a
  end

  def last_status_event = status_timeline.last

  # Le mot qui accompagne le dernier pas — l'extrait que porte la notification.
  # Pour un refus, c'est la RAISON : elle EST la note, et elle vit en colonne
  # parce que la fiche doit pouvoir l'afficher sans relire l'activité.
  def last_status_note
    return declined_reason if declined?

    details = last_status_event&.details
    details.is_a?(Hash) ? details["note"].presence : nil
  end

  # ── ISC-1161 (#1184) — « RÉSOLU POUR TOI ? » ────────────────────────────────
  #
  # La boucle se ferme chez celui qui l'a ouverte. Personne d'autre ne peut
  # répondre à sa place — pas même un bâtisseur, qui aurait tout intérêt à cocher
  # « réglé » sur ce qu'il vient de livrer.
  def confirm_resolution!(by:)
    garder_la_resolution!(by)
    update!(author_resolution: "confirmed", resolved_at: Time.current)
    recording&.record_event!(actor: by, action: "builder.resolved",
                             details: { resolution: "confirmed" })
    self
  end

  # « Non, pas pour moi » fait TROIS choses, dans cet ordre : il enregistre la
  # réponse, il pose le commentaire de l'auteur dans le fil (s'il en a écrit un),
  # et il ROUVRE. Le commentaire AVANT la réouverture : les bâtisseurs prévenus
  # de la réouverture doivent trouver les mots de l'auteur en arrivant.
  def reject_resolution!(by:, comment: nil)
    garder_la_resolution!(by)
    transaction do
      update!(author_resolution: "rejected", resolved_at: Time.current)
      recording&.record_event!(actor: by, action: "builder.resolved",
                               details: { resolution: "rejected" })
      recording&.comment!(creator: by, body: corps_de_commentaire(comment)) if comment.present?
      reopen_by_author!(by)
    end
    # ISC-1178 (#1186) — un « non » de l'auteur ROUVRE AUSSI LE CHANTIER côté
    # fabrication : l'issue se rouvre, avec ses mots à lui. Hors transaction,
    # même raison que la rédaction — le job relit depuis un autre processus.
    BuilderReopenJob.perform_later(id) if github_issue_number.present?
    self
  end

  # LA SEULE ARÊTE QUI CONTOURNE LE GRANT, et elle est nommée. L'auteur n'est pas
  # bâtisseur ; lui refuser la réouverture reviendrait à lui demander de trouver
  # quelqu'un pour dire à sa place que ce n'est pas réglé. Le contournement est
  # borné à `delivered → considering` — aucune autre arête ne passe par ici.
  def reopen_by_author!(by)
    raise NotTheAuthor unless recording&.creator_id == by&.id
    raise TransitionNotAllowed, "#{status}→considering" unless delivered?

    ecrire_le_statut!("considering", nil)
    recording&.record_event!(actor: by, action: "builder.reopened",
                             details: { from: "delivered", to: "considering" })
    prevenir_les_batisseurs(by)
    self
  end

  private

  # ISC-1167 — cf. `DELAI_DE_TRIAGE`. `recording` peut être nil le temps d'un
  # souffle (la spine sauve le recordable AVANT son recording) : le job le
  # revérifiera, il n'y a rien à décider ici.
  def enfiler_le_triage
    return if importing || triaged_at.present?
    return if recording&.creator&.ai?

    BuilderTriageJob.set(wait: DELAI_DE_TRIAGE).perform_later(id)
  end

  # ISC-1174 — la rédaction n'est enfilée QUE s'il n'y a pas déjà une issue : un
  # aller-retour `planned → considering → planned` ne doit pas en ouvrir une
  # seconde. Le job revérifie sous verrou, mais ne pas l'enfiler du tout est
  # moins cher que l'enfiler pour rien.
  def enfiler_la_redaction
    return unless issue_draftable?

    BuilderIssueDraftJob.perform_later(id)
  end

  # L'URL du dépôt configuré. Lue depuis `GithubClient` — la configuration a un
  # seul domicile (ISC-1173), et une seconde lecture d'ENV ici aurait pu pointer
  # ailleurs.
  def depot_url = "https://github.com/#{GithubClient.repo}"

  # ── ISC-1156/1157 — L'ÉCRITURE DU STATUT, ET CE QU'ELLE ENTRAÎNE ────────────

  # UN SEUL endroit écrit `status` hors de la fusion. La raison du refus est
  # posée ou EFFACÉE ici même : une raison restée en base sur une demande
  # redevenue « À l'étude » referait surface dans le bloc « Pourquoi pas » d'une
  # demande qui n'est plus refusée, et la validation « si et seulement si »
  # (B1) la rejetterait de toute façon au prochain `save`.
  def ecrire_le_statut!(cible, reason)
    attributs = { status: cible, status_changed_at: Time.current,
                  declined_reason: (cible == "declined" ? reason.to_s.strip : nil) }
    if cible == "delivered"
      attributs[:delivered_at] = Time.current
      # Nul en local et c'est ATTENDU : la variable est posée par le conteneur
      # Coolify au build. Ce qu'elle vaut est la révision réellement déployée au
      # moment où l'on a dit « livré » — B6 s'en servira pour ne jamais annoncer
      # une livraison qui n'est pas encore en ligne.
      attributs[:delivered_revision] = ENV["SOURCE_COMMIT"].presence
    end
    update!(attributs)
  end

  # La note vit dans le FIL, signée de qui l'a écrite (D6). Le corps commence par
  # la pastille du nouveau statut : lu six mois plus tard, le commentaire dit
  # tout seul de quel pas il parle, sans qu'on ait à recouper avec l'activité.
  #
  # ISC-1172 (#1185) — `summon: false` : une note de statut NE CONVOQUE PAS NOVA.
  # Depuis qu'elle accuse réception, elle est abonnée à chaque demande ; sans ce
  # drapeau, chaque « Planifié — on s'en occupe » lui aurait valu un tour de
  # suivi, et elle se serait mise à commenter le travail des bâtisseurs entre eux.
  def commenter_le_statut(cible, note, by, note_html = nil)
    return if (note.blank? && note_html.blank?) || recording.nil?

    corps = note_html.presence || ERB::Util.html_escape(note.to_s.strip)
    recording.comment!(creator: by, summon: false,
                       body: I18n.t("builder.status.comment_html",
                                    status: ERB::Util.html_escape(I18n.t("builder.statuses.#{cible}")),
                                    note: corps))
  end

  # ISC-1157 — QUI APPREND QUE ÇA AVANCE. Trois cercles, dédupliqués : celui qui
  # a demandé, ceux qui ont dit « moi aussi » (la voix abonne depuis B3, mais un
  # vote importé ou un désabonnement manuel ne doit pas les faire disparaître de
  # cette liste) et ceux qui suivent le fil. Moins l'acteur — on ne se prévient
  # pas soi-même d'un geste qu'on vient de faire.
  def prevenir_du_suivi(by)
    destinataires = destinataires_du_suivi(by)
    return if destinataires.empty?

    recording.notify!(kind: "builder_status", actor: by, recipients: destinataires)
  end

  def destinataires_du_suivi(by)
    return [] if recording.nil?

    ([ recording.creator ] + voters.to_a + recording.subscriptions.map(&:user))
      .compact.uniq - [ by ].compact
  end

  # ISC-1161 — la réouverture remonte aux BÂTISSEURS, pas aux abonnés : c'est un
  # signal de travail (« ce n'est pas réglé »), pas une nouvelle de la demande.
  # Nova est écartée — elle ne lit pas ses notifications, elle est réveillée par
  # ses propres jobs (B5).
  def prevenir_les_batisseurs(by)
    return if recording.nil?

    batisseurs = User.where(id: InterfaceGrant.where(interface: "builder", hub_id: nil).select(:user_id))
                     .where.not(kind: "ai").to_a - [ by ].compact
    return if batisseurs.empty?

    recording.notify!(kind: "builder_status", actor: by, recipients: batisseurs)
  end

  # ── ISC-1161 — les gardes de la résolution ─────────────────────────────────

  # DEUX gardes, et les deux comptent : seul l'auteur répond, et il ne répond que
  # tant que la demande est livrée. Sans la seconde, un « oui c'est réglé » posté
  # sur une demande déjà rouverte remettrait `resolved_at` sur un chantier en
  # cours — une contradiction en base que rien à l'écran n'expliquerait.
  def garder_la_resolution!(by)
    raise NotTheAuthor unless recording&.creator_id == by&.id
    raise TransitionNotAllowed, "#{status}→resolution" unless delivered?
  end

  def corps_de_commentaire(texte)
    "<div>#{ERB::Util.html_escape(texte.to_s.strip)}</div>"
  end

  # ── Les voix et les abonnements qui changent de porteur ─────────────────────

  # TRANSFÈRE, il ne copie pas : la doublon n'a plus de discussion propre, ses
  # voix comptent sur la maîtresse. Une voix dont la maîtresse a déjà l'équivalent
  # est simplement retirée — c'est l'unicité qui parle, pas une perte.
  #
  # Le CRÉATEUR de la doublon devient votant de la maîtresse : il a demandé la
  # chose, sa voix existe même s'il ne s'est jamais voté lui-même. Sauf s'il est
  # l'auteur de la maîtresse — on ne vote pas pour soi.
  def transferer_les_voix_vers(master)
    deja = master.votes.pluck(:user_id).to_set
    auteur_maitresse = master.recording&.creator_id
    candidats = votes.pluck(:user_id)
    candidats << recording.creator_id if recording&.creator_id
    rejointes = 0
    candidats.uniq.each do |user_id|
      next if deja.include?(user_id) || user_id == auteur_maitresse

      master.votes.create!(user_id: user_id)
      # UNE VOIX ABONNE, y compris quand elle arrive par une fusion : sans ça,
      # les votants de la doublon se retrouveraient à soutenir une demande dont
      # ils n'auraient plus jamais de nouvelles — l'inverse exact de ce que
      # « Moi aussi » promet (D3).
      master.recording&.subscribe!(User.find(user_id))
      deja << user_id
      rejointes += 1
    end
    votes.destroy_all
    rejointes
  end

  def transferer_les_abonnements_vers(master)
    return unless recording && master.recording

    recording.subscriptions.map(&:user).each { |user| master.recording.subscribe!(user) }
  end

  # DEUX commentaires, un de chaque côté : celui qui arrive sur la doublon dit où
  # aller, celui qui arrive sur la maîtresse dit ce qui vient de la rejoindre.
  # Écrits par `Recording#comment!` — donc l'activité, les abonnements et les
  # notifications de commentaire de la spine s'appliquent sans être réécrits.
  def commenter_la_fusion(master, by, rejointes)
    return unless recording && master.recording

    # `summon: false`, même raison qu'une note de statut (ISC-1172) : c'est de
    # l'écriture de registre, pas un message adressé à Nova.
    recording.comment!(creator: by, summon: false,
                       body: I18n.t("builder.merge.comment_duplicate_html",
                                    title: ERB::Util.html_escape(master.recording.title),
                                    url: chemin_de(master)))
    master.recording.comment!(creator: by, summon: false,
                              body: I18n.t("builder.merge.comment_master_html",
                                           title: ERB::Util.html_escape(recording.title),
                                           count: rejointes))
  end

  # Le chemin de la fiche d'une demande, depuis un modèle. Les helpers de routes
  # sont la seule façon honnête d'écrire un lien : une chaîne « /builder/… »
  # recopiée ici ne suivrait pas un renommage de route, et le commentaire
  # resterait en base à pointer nulle part.
  def chemin_de(demande)
    Rails.application.routes.url_helpers.builder_request_path(demande.recording)
  end

  def journaliser_la_fusion(master, by)
    details = { merged_into_id: master.id, merged_id: id }
    recording&.record_event!(actor: by, action: "builder.merged", details: details)
    master.recording&.record_event!(actor: by, action: "builder.merged", details: details)
  end

  # Les abonnés de la DOUBLON apprennent où la suite se passe. La notification
  # pointe la MAÎTRESSE : c'est là qu'il faut aller, et un lien vers la page
  # qu'on vient de quitter n'aiderait personne.
  def prevenir_les_abonnes_de_la_fusion(master, by)
    return unless master.recording

    destinataires = recording&.subscriptions&.map(&:user).to_a - [ by ]
    return if destinataires.empty?

    master.recording.notify!(kind: "builder_merge", actor: by, recipients: destinataires)
  end

  # ── Les étiquettes ─────────────────────────────────────────────────────────

  def noms_propres(names)
    Array(names).flat_map { |n| n.to_s.split(",") }
                .map { |n| n.strip.squeeze(" ") }
                .reject(&:blank?)
                .uniq { |n| n.downcase }
  end

  def tag_du_hub_produit(nom)
    hub = Hub.product!
    Tag.where(hub_id: hub.id).where("lower(name) = ?", nom.downcase).first ||
      Tag.create!(hub: hub, name: nom)
  end

  def journaliser_les_tags(action, noms, by)
    return if noms.empty?

    recording&.record_event!(actor: by, action: action, details: { tags: noms })
  end

  # ISC-1156 (#1184) — LA LONGUEUR EST AUSSI UNE VALIDATION, pas seulement une
  # garde de `transition!`. Sans elle, `update!(status: "declined",
  # declined_reason: "non")` depuis la console ou depuis une route à venir
  # poserait un refus que l'écran présente comme motivé et qui ne l'est pas. La
  # garde du geste donne un refus NOMMÉ (`ReasonRequired`, que l'API traduit en
  # 422) ; la validation, elle, ferme la porte de derrière.
  def declined_reason_iff_declined
    if declined? && declined_reason.blank?
      errors.add(:declined_reason, :blank)
    elsif declined? && declined_reason.to_s.strip.length < DECLINED_REASON_MIN
      errors.add(:declined_reason, :too_short, count: DECLINED_REASON_MIN)
    elsif !declined? && declined_reason.present?
      errors.add(:declined_reason, :present)
    end
  end

  def merged_into_is_another_request
    return if merged_into_id.nil?
    errors.add(:merged_into_id, :self_merge) if merged_into_id == id
  end
end
