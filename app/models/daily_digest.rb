# #803 — LE CONTENU du résumé quotidien d'une personne : l'activité visible de la
# veille, groupée par hub puis par projet, projets étoilés en tête.
#
# La bascule « Envoyer un résumé quotidien » promet un résumé de CE QUI S'EST
# PASSÉ ; le job ne savait envoyer qu'un rappel de notifications NON LUES. Qui
# lisait tout ne recevait donc jamais rien, et l'activité des projets suivis sans
# notification (un document déposé, une carte déplacée) n'apparaissait nulle part.
#
# Un objet plutôt que du code dans le mailer : « qu'y a-t-il dans le résumé de
# cette personne ? » est une question qu'on veut pouvoir poser sans fabriquer un
# mail — et le job reste bête, il itère les opt-in.
#
# PORTÉE MULTI-HUB, délibérément : une personne membre de deux hubs reçoit UN mail
# avec un bloc par hub, nommé. Deux mails le même matin se lisent comme un
# doublon ; un seul mail qui mélangerait les projets de deux hubs sans le dire
# ferait perdre sa place. L'isolation n'est pas en cause — ce sont SES hubs, elle
# y voit déjà tout, et chaque bloc passe par `Event.visible_to` du hub concerné.
class DailyDigest
  # Le regroupement par projet est celui de l'écran (`ActivityDays#wrap_up`),
  # APPELÉ et non recopié : le résumé du mail et le Résumé de la page doivent
  # ranger les mêmes choses dans le même ordre, étoiles comprises. Deux copies
  # auraient divergé au premier ajustement.
  include ActivityDays

  # `day:` force la journée résumée (les tests, une relance manuelle). Par défaut,
  # c'est la veille — calculée dans le fuseau du HUB, pas dans celui du serveur :
  # le conteneur de prod tourne en UTC, où « hier » commence jusqu'à deux heures
  # trop tôt et emporterait la soirée de l'avant-veille.
  def initialize(user:, day: nil)
    @user = user
    @day = day
  end

  attr_reader :user

  # Un bloc par hub : { hub:, date:, projects: [ entrée ], others: [ entrée ] }.
  # Hubs par nom ; dans chacun, les projets étoilés d'abord.
  #
  # Une entrée : { project:, starred:, lines: [ Ligne ] (au plus LIGNES_PAR_PROJET),
  # extra: combien de lignes de plus, total: combien en tout }.
  #
  # Boucle « emails utiles » (2026-09-27) — le corpus de prod (15 personnes, 30
  # jours) disait trois choses du mail d'avant, et chacune a sa règle ici :
  #   · 88 % des lignes du résumé de Michael étaient SES gestes : les événements
  #     dont on est l'acteur ne sont plus lus (un objet que j'ai été seul à toucher
  #     disparaît ; un objet touché aussi par d'autres reste, avec leurs gestes) ;
  #   · François ne lisait que 24 % de lignes venues de SES projets : un projet
  #     dont on n'est ni membre ni étoilé (ouvert à tout le hub, ou vu en admin)
  #     passe dans `others` — une mention, pas une liste ;
  #   · 57 % de ses lignes étaient des espèces de palette, le reste des marqueurs
  #     de plan : les deux se replient en une ligne par projet.
  def blocks
    @blocks ||= hubs.filter_map { |hub| bloc_pour(hub) }
  end

  # Une ligne d'activité, telle que le mail la dit : QUI (les acteurs, sans moi),
  # QUOI (le geste dominant), SUR QUOI (l'objet, ou le plan, ou la palette), et
  # combien d'objets elle résume quand c'est un repli.
  Ligne = Struct.new(:recording, :actors, :action, :count, keyword_init: true)

  # Cinq lignes par projet : au-delà, le mail cesse de résumer et recopie
  # l'écran d'activité — vers lequel la sixième ligne renvoie.
  LIGNES_PAR_PROJET = 5

  # Le geste qui NOMME une ligne quand un objet en a reçu plusieurs : terminer
  # dit plus que commenter, qui dit plus que créer. Le reste se lit « a modifié ».
  ACTIONS_NOMMEES = %w[completed commented created updated].freeze

  # Les recordables qui arrivent par fournées : une palette de 94 espèces n'est
  # pas 94 nouvelles, c'est UNE — « Julie a ajouté 94 espèces à la palette ».
  # (Le plan, lui, se replie par `FOLDED_INTO_ANCESTOR`, la règle de l'écran.)
  EN_FOURNEE = %w[PaletteItem].freeze

  # Boucle « emails utiles » (2026-09-27) — un ping ou un salon qui attend SUFFIT
  # à faire partir le mail, même un matin sans activité de projet. Michael : les
  # pings/chats en attente sont « l'information en top priorité » du quotidien ;
  # un mail qui se tairait précisément quand quelqu'un attend une réponse
  # manquerait sa seule raison d'être ce jour-là.
  #
  # Et l'inverse : de l'activité, mais rien dans MES projets, ne fait pas un mail
  # (« rien pour moi ⇒ rien »). Les autres projets ne sont qu'une mention au bas
  # d'un mail qui a déjà une raison de partir.
  def empty? = touched_count.zero? && waiting.empty?

  # CE QUI T'ATTEND : un `ReadingQueue` par hub qui a du non-lu — pings puis
  # salons, les mêmes lignes et les mêmes comptes que la section « À lire » de
  # l'accueil (#1263). Aucun second comptage : le mail dit exactement ce que la
  # boule rouge et l'accueil disent.
  # [ { hub:, queue: ReadingQueue } ], hubs par nom.
  def waiting
    @waiting ||= hubs.filter_map do |hub|
      queue = ReadingQueue.for(@user, hub)
      { hub: hub, queue: queue } if queue.any?
    end
  end

  # Combien de conversations et de salons attendent, tous hubs confondus — le
  # chiffre de tête du sujet. Des LIGNES, pas des messages : c'est le compte de
  # l'en-tête « À lire » (`ReadingQueue#count`).
  def waiting_count = waiting.sum { |w| w[:queue].count }

  # Combien de nouveautés dans MES projets, tous hubs confondus — le chiffre du
  # sujet. Une nouveauté = une ligne : trois commentaires sur le même document
  # en font une (la règle de `wrap_up`), 94 espèces de palette aussi.
  def touched_count = blocks.sum { |bloc| bloc[:projects].sum { |projet| projet[:total] } }

  # Les notifications non lues restent une SECTION du mail (AC 4 de #803, tranché
  # ici et documenté) : elles répondent à une autre question — « ce qui m'attend »,
  # adressé à moi — que « ce qui s'est passé ». Les retirer aurait appauvri le
  # mail. Elles ne le DÉCLENCHENT plus, en revanche : c'est l'activité qui décide,
  # sans quoi le résumé redeviendrait une relance sur des notifications parfois
  # vieilles de plusieurs jours.
  #
  # Boucle « emails utiles » (2026-09-27) — le corpus de prod montrait une section
  # qui se relisait chaque matin à l'identique : 34 des 43 non lues d'une personne
  # avaient plus d'une semaine, sept lignes « Michael Brasseur Rappel : … » chez
  # Michael, dont des doublons. Cinq règles, dans cet ordre :
  #   · FRAÎCHES seulement (moins de 7 jours) — les plus anciennes deviennent un
  #     compteur (`older_unread_count`), pas une liste répétée à vie ;
  #   · un RAPPEL ne vit qu'une journée : il a été envoyé pour la veille ou le
  #     jour même, le lendemain il ne rappelle plus rien ;
  #   · pas celles dont je suis l'ACTEUR (préparer une archive, c'est moi) — sauf
  #     un rappel, dont l'acteur est seulement le créateur de l'objet ;
  #   · une ligne par (type, objet) : trois rappels du même CA en font un ;
  #   · pas les notifications de CHAT (« a écrit dans Chat ») : le salon est déjà
  #     en tête, dans « Ce qui t'attend », avec son extrait et son lien.
  FRAICHEUR = 7.days
  VIE_D_UN_RAPPEL = 24.hours
  NOTIFICATIONS_MAX = 10

  def unread_notifications
    @unread_notifications ||= begin
      recentes = non_lues.where("notifications.created_at >= ?", FRAICHEUR.ago)
                         .includes(:actor, :mail_conversation, :mail_review, recording: :bucket).recent.limit(100).to_a
      recentes.reject { |n| n.kind == "chat" || rappel_perime?(n) || (n.actor_id == @user.id && n.kind != "reminder") }
              .uniq { |n| [ n.kind, n.recording_id || n.mail_conversation_id || n.mail_review_id || n.id ] }
    end
  end

  def older_unread_count
    @older_unread_count ||= non_lues.where("notifications.created_at < ?", FRAICHEUR.ago).count
  end

  private

  def hubs
    @user.memberships.includes(:hub).filter_map(&:hub).uniq.sort_by { |hub| hub.name.to_s.downcase }
  end

  def bloc_pour(hub)
    jour = @day || (fuseau_du(hub).now.to_date - 1)

    # Mes gestes ne sont pas LUS : filtrés en SQL, pas après coup — un objet que
    # j'ai été seul à toucher n'a alors aucun événement, et ne naît pas.
    evenements = Event.visible_to(@user, hub)
                      .where(created_at: plage_du_jour(hub, jour))
                      .where.not(actor_id: @user.id)
                      .includes(:actor, :bucket, :target).recent.to_a
    return nil if evenements.empty?

    etoiles = etoiles_dans(hub)
    mes_projets = ProjectMembership.where(user_id: @user.id, project_id: hub.projects.select(:id)).pluck(:project_id).to_set
    par_objet = evenements.group_by { |e| [ e.target_type, e.target_id ] }

    # `fold_ancestors: true` : le plan replie ses marqueurs, patches et calques,
    # comme l'écran d'activité le fait déjà (ISC-940/941).
    entrees = wrap_up(evenements, starred_ids: etoiles, fold_ancestors: true)
                .map { |projet| entree_pour(projet, par_objet) }
                .select { |entree| entree[:total].positive? }
    miens, autres = entrees.partition { |e| e[:starred] || mes_projets.include?(e[:project]&.id) }
    return nil if miens.empty? && autres.empty?

    { hub: hub, date: jour, projects: miens, others: autres }
  end

  def entree_pour(projet, par_objet)
    fournees, objets = projet[:targets].partition { |t| EN_FOURNEE.include?(t.recordable_type) }

    lignes = objets.map do |cible|
      evs = par_objet[[ "Recording", cible.id ]] || []
      Ligne.new(recording: cible, actors: acteurs(evs), action: action_dominante(evs), count: 1)
    end
    fournees.group_by(&:recordable_type).each do |type, cibles|
      evs = cibles.flat_map { |c| par_objet[[ "Recording", c.id ]] || [] }
      lignes << Ligne.new(recording: cibles.first.parent || cibles.first, actors: acteurs(evs),
                          action: evs.all? { |e| e.action == "created" } ? "#{type.underscore}_added" : "#{type.underscore}_changed",
                          count: cibles.size)
    end
    projet[:folds].each do |repli|
      lignes << Ligne.new(recording: repli[:recording], actors: acteurs(repli[:events]),
                          action: "#{repli[:kind]}_changed", count: repli[:events].map(&:target_id).uniq.size)
    end

    { project: projet[:project], starred: projet[:starred], lines: lignes.first(LIGNES_PAR_PROJET),
      extra: [ lignes.size - LIGNES_PAR_PROJET, 0 ].max, total: lignes.size }
  end

  def acteurs(evenements) = evenements.map(&:actor).compact.uniq

  def action_dominante(evenements)
    actions = evenements.map(&:action)
    ACTIONS_NOMMEES.find { |a| actions.include?(a) } || "updated"
  end

  def non_lues = Notification.where(recipient: @user, read_at: nil).with_mail_of(@user)

  def rappel_perime?(notification)
    notification.kind == "reminder" && notification.created_at < VIE_D_UN_RAPPEL.ago
  end

  def plage_du_jour(hub, jour) = fuseau_du(hub).local(jour.year, jour.month, jour.day).all_day

  def fuseau_du(hub) = ActiveSupport::TimeZone[hub.timezone.to_s] || Time.zone

  # Les étoiles bornées AU HUB du bloc : `ProjectMembership.starred` d'une personne
  # multi-hub porte les projets de tous ses hubs, et un id étranger ne changerait
  # rien à l'ordre — mais la requête reste celle du hub qu'on résume, comme le
  # reste du bloc.
  def etoiles_dans(hub)
    ProjectMembership.starred.where(user_id: @user.id, project_id: hub.projects.select(:id)).pluck(:project_id)
  end
end
