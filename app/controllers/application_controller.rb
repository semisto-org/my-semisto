class ApplicationController < ActionController::Base
  include Authentication
  include Tenancy
  include NotificationsSidebar

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  around_action :switch_locale

  # ISC-1072 (#1170) — le refus de la garde d'écriture au modèle devient un refus
  # HTTP. `head :forbidden` et non 404 : la question « ce projet existe-t-il pour
  # toi ? » lui répond OUI depuis le 2026-09-09 — il a le droit de le lire. Lui
  # répondre 404 mentirait sur ce qu'il a sous les yeux. Même arbitrage que le
  # refus de coordination du design (#1159).
  rescue_from Project::ReadOnlyAccess, with: :refuser_lecture_seule

  # « Vu en ligne » : on note la présence de l'utilisateur INTERNE courant. Throttlé
  # au niveau modèle (User#record_seen!), donc pas d'écriture à chaque requête. Le
  # portail My Semisto n'hérite PAS d'ApplicationController (sujet Member distinct),
  # il n'est donc jamais concerné — la présence ne trace QUE l'app interne.
  before_action :record_user_presence

  # ISC-1266→1272 (#1256) — LES FENÊTRES DU JOUR pour le bouton flottant vers
  # l'événement en cours. Une seule mesure par requête, et PARESSEUSE : seul le
  # partial `shared/_current_event_button` l'appelle, et il n'est rendu que par
  # le layout `application` (ISC-1273). Le mur de projection, le portail membres
  # et les écrans publics ne paient donc rien du tout.
  #
  # ISC-1271 — L'ÉVÉNEMENT DONT ON REGARDE LA PAGE EST RETIRÉ ICI, au serveur, et
  # pas dans le contrôleur Stimulus : un bouton qui propose d'aller là où l'on est
  # déjà doit être absent du HTML, y compris sans JavaScript — c'est ce qu'un
  # test d'intégration peut prouver. Les écrans FILS de l'événement (ordre du
  # jour, compte rendu, projection) comptent comme « sa page » ; le préfixe est
  # comparé segment à segment pour que `/schedule_entries/12` ne masque jamais
  # `/schedule_entries/123`.
  helper_method :current_event_windows
  def current_event_windows
    return @current_event_windows if defined?(@current_event_windows)
    return @current_event_windows = [] unless Current.user && current_hub

    fenetres = CurrentEventsQuery.new(user: Current.user, hub: current_hub).windows
    @current_event_windows = fenetres.reject { |f| sur_la_page_de_l_evenement?(f.recording_id) }
  end

  helper_method :unread_notifications_count
  def unread_notifications_count
    return 0 unless Current.user
    @unread_notifications_count ||= Notification.where(recipient: Current.user, read_at: nil).count
  end

  # #1261 (ISC-1312) — LE NON-LU DE LA PERSONNE, PINGS COMPRIS, LU UNE FOIS.
  #
  # `unread_notifications_count` n'est plus qu'une des deux composantes : les
  # pings n'ont jamais de ligne `Notification` (ISC-66) et n'allumaient donc
  # rien. Les trois surfaces — lanceur d'en-tête, boule de la My Bar, pastille
  # de la barre latérale — lisent CE point-ci, aucune ne recalcule sa part.
  #
  # UN SEUL CHEMIN DE MESURE, en requête comme hors requête : `UnreadTally.for`.
  # La première écriture de cette issue réemployait ici l'agrégat que la barre a
  # déjà calculé pour ses jetons (`sidebar_ping_unread_counts`, #1056) pour
  # s'épargner une requête. C'était faux d'un plafond : `sidebar_pings` s'arrête
  # aux VINGT conversations les plus récentes, quand la boule doit dire le
  # non-lu de TOUTES les conversations du hub (ISC-1314, « toutes conversations
  # du hub confondues »). Au-delà de vingt, la page rendue et la diffusion Turbo
  # auraient affiché deux nombres différents sur le même bouton — et c'est la
  # diffusion, arrivée après, qui aurait eu le dernier mot. Le coût réel est un
  # `GROUP BY` de plus par requête, sur la même jointure indexée que la barre.
  # #1263 (ISC-1331) — …et depuis cette tranche, le chemin de mesure passe par
  # `ReadingQueue`, qui tient les DEUX agrégats dont `UnreadTally` prend la
  # somme. Rien ne change pour le compteur (mêmes requêtes, mêmes nombres : la
  # somme d'un `GROUP BY` est ce que `total_unread_for` calculait déjà) ; ce qui
  # change, c'est que la section « À lire » de l'accueil lit les MÊMES tables
  # déjà chargées au lieu d'en refaire deux à côté. Le détail par conversation
  # et par salon est de toute façon calculé — le jeter pour le recalculer au
  # rendu aurait été le troisième comptage du non-lu.
  helper_method :unread_tally
  def unread_tally
    @unread_tally ||= reading_queue.tally
  end

  # La file « À lire » (#1263). Mémoïsée par requête : les COMPTES sont calculés
  # ici (le lanceur d'en-tête les veut sur toutes les pages), les LIGNES restent
  # paresseuses et ne coûtent que sur l'accueil, qui seul les rend.
  helper_method :reading_queue
  def reading_queue
    @reading_queue ||= ReadingQueue.for(Current.user, current_hub)
  end

  # ── #872 — une requête SPÉCULATIVE ne doit RIEN changer ──────────────────────
  #
  # Symptôme rapporté par Mohammad le 2026-08-24 : « dès que je mets le curseur
  # dessus ils disparaissent, sans que j'aie eu le temps de les lire ».
  #
  # Cause : Turbo 8 PRÉCHARGE au survol. `turbo.min.js` écoute `mouseenter` en
  # capture et lance un GET sur tout `a[href]` non exclu. Or deux de nos GET
  # MUTENT — `notifications#open` marque lu, `pings#quick_reply` et `pings#show`
  # marquent la conversation lue. Survoler suffisait donc à consommer ce qu'on
  # n'avait pas encore lu ; et pour une notification, `after_update_commit`
  # diffuse un `remove` de sa ligne — elle s'efface littéralement sous le
  # curseur.
  #
  # La correction de fond est ici, au serveur, et pas seulement sur les liens :
  # un `data-turbo-prefetch="false"` ne protège que de NOTRE client. Le
  # préchargement spéculatif est aussi le fait du navigateur lui-même
  # (`Sec-Purpose: prefetch`, prerender de Chrome), d'un scanner de liens ou
  # d'un client mail. Un GET qui mute est le défaut ; l'en-tête ne fait que
  # nommer qui l'a déclenché.
  #
  # `X-Sec-Purpose` est l'en-tête que pose Turbo (JS ne peut pas écrire
  # `Sec-Purpose`, qui est interdit aux scripts) ; `Sec-Purpose` est celui que
  # posent les navigateurs pour leur propre spéculation. On lit les deux.
  helper_method :requete_speculative?
  def requete_speculative?
    %w[X-Sec-Purpose Sec-Purpose].any? { |cle| request.headers[cle].to_s.include?("prefetch") }
  end

  # La Messagerie EN PANNEAU (Michael, 2026-10-07) : la My Bar l'ouvre dans un
  # cadre par-dessus la page courante, au lieu d'y naviguer. Dans ce cadre, la
  # page se rend sans le chrome (en-tête, My Bar, barre latérale) : c'est déjà
  # celui de la page du dessous. Le premier chargement porte `panneau=1` ; les
  # visites Turbo suivantes, l'en-tête que pose `messagerie_dans_panneau_controller`.
  # Limité aux écrans de la Messagerie : une autre page ne s'ouvre jamais là.
  helper_method :dans_panneau_messagerie?
  def dans_panneau_messagerie?
    return @dans_panneau_messagerie if defined?(@dans_panneau_messagerie)

    @dans_panneau_messagerie = controller_path == "messagerie" &&
      (params[:panneau] == "1" || request.headers["X-Panneau-Messagerie"] == "1")
  end

  private

  # ISC-1271 (#1256) — « je suis déjà sur cette page ». Voir `current_event_windows`.
  def sur_la_page_de_l_evenement?(recording_id)
    racine = schedule_entry_path(recording_id)
    request.path == racine || request.path.start_with?("#{racine}/")
  end

  # ISC-1072 — le refus se DIT, sans corps : Turbo affiche l'écran d'erreur, l'API
  # a son propre traducteur (`Api::V1::BaseController`), et la console lève.
  def refuser_lecture_seule = head :forbidden

  # ISC-1072 (#1170) — LA GARDE POUR CE QUI N'ÉCRIT PAS DE MODÈLE GARDÉ.
  #
  # `ProjectWriteGuarded` couvre la spine, les recordables et les annexes : c'est
  # la frontière, et elle se suffit presque partout. Restent les gestes dont
  # l'effet vit AILLEURS que dans un enregistrement du projet — corriger un
  # Contact du hub depuis une inscription, par exemple. Leur garde tenait par la
  # VISIBILITÉ du participant ; depuis le 2026-09-09 la visibilité n'est plus une
  # garde d'écriture, et il faut la demander.
  #
  # Même refus, même code, même exception : c'est la lecture du même invariant,
  # pas une seconde règle.
  def exiger_ecriture!(projet)
    raise Project::ReadOnlyAccess, projet unless projet&.writable_by?(Current.user)
  end

  def record_user_presence
    Current.user&.record_seen!
  end

  # #252 — le composant date+heure du DS (TnFormBuilder#date_time_row) poste deux
  # champs `<attr>_date` + `<attr>_time` ; on les recombine AVANT le `permit` en un
  # String "YYYY-MM-DDTHH:MM" que les actions parsent déjà (Time.zone.parse).
  # Sans `<attr>_date` posté, no-op — les clients/tests qui postent `<attr>`
  # directement restent valides. L'heure vide vaut 00:00 (« toute la journée »).
  def combine_date_time!(scoped, *attrs)
    return unless scoped.respond_to?(:delete)
    attrs.each do |attr|
      date = scoped.delete("#{attr}_date")
      time = scoped.delete("#{attr}_time")
      next if date.blank?
      scoped[attr] = "#{date}T#{time.presence || "00:00"}"
    end
  end

  # ISC-443 — les recordings que l'utilisateur courant a le droit d'ouvrir.
  #
  # `Recording.in_hub(hub)` ne dit que « dans ce hub » : un projet
  # `invite_only` appartient au hub sans être ouvert à tous ses membres. Chercher
  # un recording avec `in_hub` laissait donc n'importe quel membre lire un
  # document ou un message d'un projet où il n'était pas invité — et y écrire,
  # jusqu'à le mettre à la corbeille. `projects#show` appliquait pourtant la règle
  # depuis toujours ; elle vivait en trois exemplaires et aucun des contrôleurs de
  # contenu ne la consommait.
  #
  # Tout chemin qui RÉSOUT un recording passe par ici. `in_hub` reste légitime
  # pour compter ou agréger à l'échelle du hub, jamais pour ouvrir une porte.
  def visible_recordings = Recording.visible_to(Current.user, current_hub)

  # #1170 (ISC-1071) — CE QU'ON A LE DROIT D'OUVRIR, qui n'est plus ce qu'on a le
  # droit d'écrire. Décision Michael du 2026-09-09 : « il n'y aurait pas de projet
  # secret dans Terranova ». Ce scope sert à RÉSOUDRE un élément par son
  # identifiant, jamais à peupler une liste — `visible_recordings` reste la porte
  # des listes, et c'est ce qui tient la recherche et l'accueil à l'identique
  # (ISC-1073/1074).
  def openable_recordings = Recording.openable_by(Current.user, current_hub)

  # La Messagerie (vue « façon Slack », 2026-10-05) rend les MÊMES formulaires de
  # chat que le salon et le ping. Leurs gestes (envoyer, modifier, booster,
  # supprimer) revenaient sur l'écran de l'outil, ce qui éjectait de la
  # Messagerie à chaque message. On y revient donc quand c'est d'elle qu'on
  # vient — et seulement sur CE salon ou CE ping (`messagerie`), jamais sur un
  # chemin lu dans le referer : l'en-tête est fourni par le client.
  #
  # #1444 — le panneau d'un FIL de ce canal (`…/fils/42`) est aussi la
  # Messagerie : on y revient, fil ouvert. Le chemin reste construit ici (le
  # canal) plus un identifiant numérique, jamais recopié tel quel du referer.
  def retour_au_chat(defaut, messagerie:, **options)
    origine = (URI.parse(request.referer.to_s) rescue nil)
    meme_hote = origine && origine.host == request.host
    fil = meme_hote && origine.path[%r{\A#{Regexp.escape(messagerie)}/threads/(\d+)\z}, 1]
    cible =
      if fil then "#{messagerie}/threads/#{fil}"
      elsif meme_hote && origine.path == messagerie then messagerie
      else defaut
      end
    redirect_to(cible, **options)
  end

  # #1170 (ISC-1071) — les projets du hub qu'on a le droit d'ouvrir : la spine,
  # PLUS tout projet actif du hub, en lecture seule. `accessible_projects` ne
  # bouge pas d'un iota.
  def openable_projects = Project.openable_by(Current.user, current_hub)

  # ISC-1071 — « je ne fais que lire ce projet ». Lu par les vues pour ne rendre
  # aucune affordance d'écriture ; la frontière, elle, est au modèle.
  helper_method :project_read_only?
  def project_read_only?(project)
    return false if project.nil? || Current.user.nil?

    !project.writable_by?(Current.user)
  end

  # ISC-1071 — « cet écran, je ne fais que le LIRE ». Le point de lecture unique
  # des vues : les partials partagés (barre permanente, fil de commentaires,
  # barre de boost, bloc d'abonnés) l'interrogent, et toutes les pages d'outils en
  # héritent d'un coup — aucune règle d'accès recopiée dans une vue.
  #
  # Ce n'est PAS la frontière : elle est au modèle (`ProjectWriteGuarded`). C'est
  # ce qui évite de proposer un geste qui répondra 403.
  helper_method :lecture_seule?
  def lecture_seule?(cible = nil)
    return true if salon_archive?(cible)

    project_read_only?(projet_de_l_ecran(cible) || projet_de_l_ecran(@project))
  end

  # Michael, 2026-10-07 — le salon d'un projet ARCHIVÉ se lit, on n'y écrit
  # plus : désarchiver le projet réactive le canal. Le reste du projet archivé
  # garde ses règles ; seul le chat se fige. La frontière est au modèle
  # (`CampfireLine#refuser_si_salon_archive`), ceci évite d'offrir le geste.
  helper_method :salon_archive?
  def salon_archive?(cible)
    cible.is_a?(Recording) && cible.recordable_type == "Campfire" && cible.bucket&.archived? == true
  end

  # Supprimer un canal de la Messagerie (Michael, 2026-11-02 : Chris cherchait
  # comment supprimer le canal qu'il venait de créer). Qui peut : la personne
  # qui l'a créé, ou un admin du hub. Le geste met le canal à la corbeille du
  # projet, d'où il se restaure. Un seul prédicat, lu par la vue ET par
  # `CampfiresController#destroy`.
  helper_method :salon_supprimable?
  def salon_supprimable?(cible)
    return false unless cible.is_a?(Recording) && cible.recordable_type == "Campfire"
    return false if Current.user.nil? || salon_archive?(cible)

    cible.creator_id == Current.user.id || current_membership&.admin? == true
  end

  def projet_de_l_ecran(cible)
    return nil if cible.nil?
    return cible if cible.is_a?(Project)

    cible.respond_to?(:bucket) ? cible.bucket : nil
  end

  # #479 — l'écran d'un outil ne rend JAMAIS un recording d'un autre type :
  # `/schedules/<id d'un Todoset>` doit être un 404, pas un calendrier plausible
  # mais faux (titre « To-dos », lien iCal sur un non-calendrier). La recherche
  # est bornée au(x) type(s) que l'écran attend. Les contrôleurs de la spine,
  # polymorphes par conception (archive, bookmark, boost, commentaire, Up Next),
  # sont déclarés dans `tool_screen_type_guard_lint_test` — eux seuls gardent
  # `visible_recordings.find` nu.
  # #822 — LE POINT DE PASSAGE UNIQUE. Tout écran de détail obtient son recording
  # par ici : c'est donc ici que se pose la trace « j'ai ouvert ça », et pas dans
  # quinze contrôleurs qu'il faudrait ensuite tenir d'accord.
  #
  # La trace n'est posée QUE sur un `show` en GET. `visible_recording!` sert
  # aussi aux `edit`, `update`, `destroy` et à des actions de liste : y compter
  # une visite ferait remonter dans ⌘J des éléments qu'on a modifiés ou jetés,
  # pas ceux qu'on a CONSULTÉS. La nuance est tout le propos de l'issue.
  #
  # #1059 — `scope:` existe pour LES ÉCRANS DU DESIGN, et pour eux seuls : la
  # coordination Design Labs lit un chantier dont on n'est pas membre
  # (`Recording.readable_with_design_coordination`). Le reste de la garde — type
  # attendu, outil éteint par le hub, trace de visite — ne se recopie pas dans un
  # second contrôleur : c'est exactement ce que cette méthode existe pour éviter.
  # #1170 (ISC-1071) — LE DÉFAUT A CHANGÉ, ET C'EST LE CŒUR DE L'ISSUE. Tout
  # écran de détail obtient son élément par ici ; en faisant passer CE point de
  # passage unique de `visible_recordings` à `openable_recordings`, les pages de
  # tous les outils d'un projet s'ouvrent en lecture d'un seul geste, sans
  # recopier une règle d'accès dans cent contrôleurs. Ce qu'on y GAGNE en lecture,
  # `ProjectWriteGuarded` le referme en écriture : un `edit` s'ouvre, l'`update`
  # qui suit répond 403. Les LISTES, elles, n'ont pas bougé (`visible_recordings`).
  def visible_recording!(types, id, scope: openable_recordings)
    recording = scope.where(recordable_type: Array(types).map(&:to_s)).find(id)
    raise ActiveRecord::RecordNotFound if tool_disabled_dans_le_hub?(recording)
    # Un canal supprimé (2026-11-02) n'est plus un endroit où l'on lit ni où
    # l'on écrit : il attend dans la corbeille du projet qu'on le restaure.
    raise ActiveRecord::RecordNotFound if recording.recordable_type == "Campfire" && recording.status == "trashed"

    note_visit(recording)
    recording
  end

  # 2026-10-08 (Michael) — un geste du coffre (dépôt, lien cloud, dossier, lot,
  # archive) RAMÈNE LÀ D'OÙ L'ON VIENT. La lentille Academy rend le coffre du
  # projet Academy dans sa propre page (`academio/documents`) ; ses formulaires
  # portent `retour=academio`, et sans ce détour chaque dépôt renverrait la
  # coordination dans le projet qu'elle voulait justement ne plus ouvrir.
  # Le paramètre ne choisit qu'une page de la lentille, jamais une URL libre :
  # aucune redirection ouverte possible.
  def chemin_retour_coffre(vault)
    return vault_path(vault) unless params[:retour] == "academio"

    academio_documents_path(dossier: vault.id)
  end

  # 2026-10-28 — un geste de l'outil Tâches RAMÈNE LÀ D'OÙ L'ON VIENT. La lentille
  # Academy › Tâches rend les listes de plusieurs projets dans sa propre page
  # (`academio/tasks`) avec les partiels de l'écran To-dos ; sans ce détour,
  # renommer une liste ou ajouter une tâche renverrait la coordination dans le
  # projet. Le Referer ne choisit qu'une page de la lentille et ses deux filtres,
  # jamais une URL libre : aucune redirection ouverte possible.
  def todoset_return_path(todoset, **opts)
    lentille = academio_tasks_referer_state
    return todoset_path(todoset, **opts) unless lentille

    academio_tasks_path(**lentille, **opts.except(:display).compact)
  end

  def academio_tasks_referer_state
    uri = URI.parse(request.referer.to_s)
    return unless uri.path == academio_tasks_path && (uri.host.nil? || uri.host == request.host)

    Rack::Utils.parse_query(uri.query.to_s).slice("session_id", "filtre").compact_blank.symbolize_keys
  rescue URI::InvalidURIError
    nil
  end

  # #1025 — un outil ÉTEINT PAR LE HUB n'a plus d'écran, lien direct compris.
  # C'est ce qui distingue la bascule du hub de la bascule par projet (#616,
  # « Customize tools »), où l'écran reste joignable : le projet range son dock,
  # le hub dit que l'outil n'existe pas ici. Rien n'est détruit pour autant —
  # les recordings restent en base, la recherche et l'activité les connaissent,
  # et réactiver l'outil rouvre l'écran sur exactement le même contenu.
  #
  # Le raccourci sur la liste vide est ce qui rend la garde gratuite : aucun hub
  # ne naît avec un outil éteint, et `Recording#root_recording` remonte la chaîne
  # des parents — on ne la paie que dans un hub qui a vraiment éteint quelque
  # chose.
  def tool_disabled_dans_le_hub?(recording)
    eteints = Tool.disabled_kinds_for(current_hub)
    return false if eteints.empty?

    eteints.include?(recording.tool_kind)
  end

  def note_visit(recording)
    return unless Current.user && request.get? && action_name == "show"

    RecordingVisit.touch_visit(user: Current.user, recording: recording)
  rescue StandardError
    # Une trace de confort ne doit JAMAIS faire échouer l'écran qu'elle observe.
    nil
  end

  # ISC-444 — les projets que l'utilisateur courant a le droit d'ouvrir. Décision
  # Michael du 2026-07-31 : **un grant d'interface ouvre la LENTILLE, pas les
  # projets**. Academio et Conceptio listaient tous les projets de leur type dans
  # le hub ; un porteur du grant voyait donc des activités `invite_only` où il
  # n'était pas invité. Une seule règle d'accès pour toute l'app, quelle que soit
  # la porte d'entrée.
  def accessible_projects = Project.accessible_to(Current.user, current_hub)

  # Locale precedence: user choice → hub default → app default (fr).
  def switch_locale(&action)
    locale = Current.user&.locale.presence ||
             Current.hub&.default_locale.presence ||
             I18n.default_locale
    locale = I18n.default_locale unless I18n.available_locales.map(&:to_s).include?(locale.to_s)
    I18n.with_locale(locale, &action)
  end
end
