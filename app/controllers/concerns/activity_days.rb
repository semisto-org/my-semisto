# #742 — le MOTEUR du fil d'activité, partagé par l'écran Activité du hub
# (art. 1160) et le « Mon activité » de la My Bar : le filtre texte, le
# groupement par jour, les marqueurs de SILENCE et le repli par sujet.
#
# Il vivait en `private` dans `ActivityController`. Le second écran l'aurait
# recopié — et la règle du silence, celle qui s'était déjà trompée de côté une
# fois (« calculé du côté ancien », cf. `build_days`), aurait divergé sans que
# rien ne le dise.
module ActivityDays
  extend ActiveSupport::Concern

  # Le texte d'une ligne d'activité : le titre de l'objet, le projet, l'acteur.
  # Pour l'acteur, on filtre sur ce qui est AFFICHÉ (`display_name` retombe sur
  # l'email quand le nom manque) : filtrer sur `users.name` seul rendrait
  # introuvables les personnes qui n'en ont pas — celles-là mêmes que l'écran
  # désigne par leur email.
  FILTER_SQL = <<~SQL.squish.freeze
    EXISTS (SELECT 1 FROM recordings r
            WHERE r.id = events.target_id AND events.target_type = 'Recording' AND r.title ILIKE :q)
    OR EXISTS (SELECT 1 FROM projects p WHERE p.id = events.bucket_id AND p.name ILIKE :q)
    OR EXISTS (SELECT 1 FROM users u WHERE u.id = events.actor_id
               AND COALESCE(NULLIF(u.name, ''), u.email_address) ILIKE :q)
  SQL

  # ISC-940/941 — LES OBJETS QUI NE SE LISENT PAS UN PAR UN.
  #
  # Un plan qu'on édite est UN geste ; quinze marqueurs posés n'en sont pas
  # quinze. Le repli existant travaille par RECORDING (trois commentaires sur le
  # même document font une ligne) ; celui-ci travaille par OBJET GOUVERNANT — le
  # plan pour ses marqueurs, patches, lignes de composition, volumes et calques ;
  # le hill chart pour ses instantanés.
  #
  # On ne change RIEN à ce qui est ENREGISTRÉ : le plan continue d'émettre un
  # événement par objet (l'activité du projet, la corbeille et l'API s'appuient
  # dessus). C'est la LECTURE qui replie, pas l'écriture qui appauvrit.
  #
  # Le tableau est explicite plutôt que déduit : `Annotation` (une remarque posée
  # sur le plan) et `DesignVersion` (une version figée) descendent aussi d'un
  # Concept, et ce sont des gestes à part entière — les replier dans « le plan a
  # été mis à jour » ferait disparaître ce qui a été DIT.
  FOLDED_INTO_ANCESTOR = {
    "PlantMarker" => :plan,
    "Patch" => :plan,
    "PatchItem" => :plan,
    "CanvasFeature" => :plan,
    "SketchLayer" => :plan,
    "HillChartSnapshot" => :hill_chart
  }.freeze

  # Le type de recordable qui GOUVERNE chaque famille : la scène `Concept` (« le
  # plan » côté utilisateur) et le `Todoset` qui porte le hill chart.
  ANCESTOR_TYPES = { plan: "Concept", hill_chart: "Todoset" }.freeze

  # Garde-fou de la remontée : la spine est plate (Concept > Patch > PlantMarker
  # au plus profond). Huit niveaux laissent de la marge sans qu'une boucle de
  # parents — impossible en théorie, coûteuse en pratique — fasse tourner la
  # requête indéfiniment.
  ANCESTOR_DEPTH = 8

  private

  # ISC-908 (#1038) — LE FIL, EN SQL, ET SA SEULE DÉFINITION.
  #
  # Il vivait en `private` dans `ActivityController#filtered_scope`. La page d'un
  # projet en demande exactement la même matière, bornée à un bucket : recopiée,
  # la borne d'accès (`Event.visible_to`) aurait fini par diverger, et un écran
  # aurait montré ce que l'autre cache. Elle est donc ici, avec le moteur, à côté
  # de `FILTER_SQL` qu'elle applique.
  #
  # `project_id` n'est pas un ajout pour cette issue : c'est le filtre projet que
  # l'écran global porte déjà. La page du projet le passe en dur au lieu de le
  # lire dans l'URL — même fil, même règle, deux portes.
  def activity_feed_scope(hub:, project_id: nil, person_id: nil, q: nil)
    scope = Event.visible_to(Current.user, hub)
    scope = scope.where(bucket_id: project_id) if project_id
    scope = scope.where(actor_id: person_id) if person_id
    scope = scope.where(FILTER_SQL, q: "%#{Event.sanitize_sql_like(q)}%") if q.present?
    scope
  end

  # LA TRANCHE : l'ordre, les préchargements et le plafond. `id` en second critère
  # de tri parce que deux événements de la même microseconde (une fournée créée
  # dans la même transaction) doivent avoir un ordre STABLE — sinon la frontière
  # entre deux tranches en perd un.
  #
  # `bucket: :pole` : la pastille de projet du résumé prend la couleur de son pôle
  # (#1030). Sans le préchargement, une journée à dix projets demanderait dix
  # requêtes de plus par tranche.
  def activity_slice(scope, limit:)
    scope.includes(:actor, :target, bucket: :pole).order(created_at: :desc, id: :desc).limit(limit).to_a
  end

  # LE POINTAGE DE LA TRANCHE (ISC-884/885, #1033), partagé par l'écran du hub et
  # par la page du projet. La fenêtre est celle de la tranche : en haut le jour du
  # curseur (`after_day`, `nil` sur la première tranche), en bas le jour du dernier
  # événement — sauf sur la dernière tranche, sans borne basse. Voir le long
  # commentaire d'`ActivityController#pointages_de_la_tranche`, qui l'a écrite.
  #
  # `q` présent éteint l'encart : un fil filtré par un terme est un résultat de
  # recherche, pas le compte d'une journée.
  def activity_pointages(events, next_cursor, hub:, person: nil, project: nil, q: nil)
    return nil if q.present?

    Reports::TimesheetDaySummary.new(
      user: Current.user, hub: hub,
      from: (events.last&.created_at&.to_date if next_cursor),
      to: activity_cursor_day,
      person: person, project: project
    ).by_date
  end

  # Le jour porté par le curseur de la tranche précédente. Illisible vaut absent.
  def activity_cursor_day(raw = params[:after_day])
    Date.iso8601(raw.to_s)
  rescue Date::Error
    nil
  end

  # Les jours du fil, et — entre deux — le SILENCE qui les sépare.
  #
  # Chez eux, le fil écrit « No activity for 4 days », « No activity for 28
  # days ». Sans ces marques, deux en-têtes de jour qui se suivent donnent
  # l'illusion d'un fil continu : on ne peut pas distinguer « hier » de « il y a
  # trois semaines » sans lire et soustraire deux dates. Sur un hub où l'activité
  # est irrégulière — le nôtre — c'est l'information principale.
  # Le résumé d'une journée : ses projets, et dans chacun les OBJETS touchés —
  # une ligne par objet, pas une par événement. Trois commentaires sur le même
  # document font bouger un document, pas trois choses.
  #
  # #803 — les projets ÉTOILÉS passent DEVANT, comme dans le Wrap-up de Basecamp.
  # L'ordre était alphabétique : le projet qu'on a explicitement désigné comme
  # important se retrouvait noyé entre « Ateliers » et « Zonage », et le résumé
  # ouvrait sur ce que l'alphabet avait choisi. L'étoile est le seul signal que la
  # personne nous ait donné sur ce qui compte — le résumé le respecte, puis range
  # le reste par nom.
  #
  # ISC-940/941 — `fold_ancestors:` replie en plus PAR OBJET GOUVERNANT (le plan
  # pour ses marqueurs, le hill chart pour ses instantanés). Un drapeau, et pas
  # le comportement par défaut : `wrap_up` sert aussi le résumé quotidien par
  # e-mail, qui n'a pas demandé ce repli et ne doit pas changer sous nos pieds.
  def wrap_up(events, starred_ids: starred_project_ids, fold_ancestors: false)
    etoiles = starred_ids.to_a.map(&:to_i).to_set
    gouvernants = fold_ancestors ? gouvernants_pour(events) : {}

    events.group_by(&:bucket)
          .sort_by { |projet, _| [ etoiles.include?(projet&.id) ? 0 : 1, projet&.name.to_s.downcase ] }
          .map do |projet, evenements|
      # Les événements qui se replient dans un objet gouvernant quittent la liste
      # des objets touchés : sans ça, le plan aurait sa ligne ET ses quinze
      # marqueurs alignés dessous.
      replies, restants = evenements.partition { |e| gouvernant_de(e, gouvernants) }
      cibles = restants.map(&:target).uniq.select { |t| t.is_a?(Recording) }
      # #1030 — CE QUI N'EST PAS UN RECORDING. Un renommage de projet, un réglage
      # de hub, une ouverture de portail visent le projet lui-même ou un objet
      # hors spine : le résumé, qui liste des OBJETS TOUCHÉS, les laissait de
      # côté. Tant que la frise les montrait, ils restaient lisibles quelque part.
      # Elle a disparu — et le fil se serait tu sur eux, en silence, ce qui est
      # exactement le défaut que les marqueurs de silence servent à éviter.
      # Dédoublonnés par (action, cible) : renommer deux fois de suite ne fait pas
      # deux lignes, comme trois commentaires ne font pas trois objets.
      autres = restants.reject { |e| e.target.is_a?(Recording) }
                       .uniq { |e| [ e.action, e.target_type, e.target_id ] }
      { project: projet, targets: cibles, others: autres,
        folds: replis_de(replies, gouvernants), starred: etoiles.include?(projet&.id) }
    end
  end

  # L'ancêtre gouvernant de chaque cible, EN BASE : une remontée récursive du lien
  # `parent_id`, en UNE requête. Fait en Ruby, quinze marqueurs demanderaient
  # trente `recording.parent` — et le fil d'un hub actif en fait quinze fois plus.
  #
  # Retourne { id de la cible => Recording gouvernant }. Une cible dont l'ancêtre
  # est introuvable (objet orphelin, parent purgé) n'entre pas dans le tableau :
  # elle garde sa ligne à elle, ce qui est le comportement d'avant.
  def gouvernants_pour(events)
    graines = events.filter_map do |e|
      e.target_id if e.target_type == "Recording" &&
        FOLDED_INTO_ANCESTOR.key?(e.target.is_a?(Recording) ? e.target.recordable_type : nil)
    end.uniq
    return {} if graines.empty?

    couples = remontee_sql(graines)
    ancetres = Recording.where(id: couples.values.uniq).includes(:bucket).index_by(&:id)
    couples.filter_map { |graine, ancetre_id| [ graine, ancetres[ancetre_id] ] if ancetres[ancetre_id] }.to_h
  end

  def remontee_sql(graines)
    sql = ActiveRecord::Base.sanitize_sql_array([ <<~SQL.squish, { ids: graines, types: ANCESTOR_TYPES.values, max: ANCESTOR_DEPTH } ])
      WITH RECURSIVE remontee(graine, id, parent_id, recordable_type, profondeur) AS (
        SELECT r.id, r.id, r.parent_id, r.recordable_type, 0
          FROM recordings r WHERE r.id IN (:ids)
        UNION ALL
        SELECT m.graine, p.id, p.parent_id, p.recordable_type, m.profondeur + 1
          FROM remontee m JOIN recordings p ON p.id = m.parent_id
         WHERE m.profondeur < :max
      )
      SELECT DISTINCT ON (graine) graine, id FROM remontee
       WHERE profondeur > 0 AND recordable_type IN (:types)
       ORDER BY graine, profondeur
    SQL
    Recording.connection.select_rows(sql).to_h
  end

  # L'ancêtre d'un événement — et le CONTRÔLE D'ISOLATION qui va avec : on ne
  # replie que dans un objet du MÊME projet. Les événements arrivent déjà bornés
  # par `Event.visible_to` ; refuser un ancêtre d'ailleurs garantit qu'aucun
  # repli ne peut faire apparaître une ligne d'un projet qu'on ne voit pas, même
  # si un jour la spine acceptait un parent d'un autre bucket.
  def gouvernant_de(event, gouvernants)
    return nil unless event.target_type == "Recording"

    ancetre = gouvernants[event.target_id]
    ancetre if ancetre && ancetre.bucket_id == event.bucket_id
  end

  # Une entrée par objet gouvernant : { recording:, kind:, events: }. Ordonnées
  # par titre pour que deux lectures de la même journée rangent pareil.
  def replis_de(events, gouvernants)
    events.group_by { |e| gouvernant_de(e, gouvernants) }
          .map { |ancetre, groupe| { recording: ancetre, kind: ANCESTOR_TYPES.key(ancetre.recordable_type), events: groupe } }
          .sort_by { |repli| repli[:recording].title.to_s.downcase }
  end

  # Les projets étoilés de la personne courante. Sur un écran, c'est `Current.user`
  # qui répond ; hors requête (le résumé quotidien tourne dans un job, sans session)
  # l'appelant passe `starred_ids:` lui-même — la liste est alors bornée au hub qu'il
  # est en train de résumer.
  def starred_project_ids(user = Current.user)
    return [] if user.nil?

    ProjectMembership.starred.where(user_id: user.id).pluck(:project_id)
  end

  # ISC-885 (#1033) — LES JOURNÉES NAISSENT DE L'UNION des événements et des
  # jours POINTÉS. Elles ne naissaient que des événements
  # (`events.group_by { … }`) : une date sans événement ne pouvait pas
  # apparaître, même si l'équipe y avait passé la journée. Une journée de
  # travail sans une seule modification dans Terranova est une journée pleine
  # qui, dans le fil, n'existait pas.
  #
  # L'AJOUT EST OPT-IN, comme `fold_creations` l'est déjà : ce concern est
  # PARTAGÉ avec « Mon activité » (`MyActivityController`), qui ne passe pas
  # `pointages:` et ne change donc pas d'un pixel. Un paramètre, pas une
  # branche cachée — et un banc de non-régression le prouve.
  #
  # LA RÈGLE DU SILENCE compte l'union elle-même, sans une ligne de plus : elle
  # se calcule sur `groupes`, qui EST désormais l'union. Elle ne peut donc plus
  # annoncer un vide de trois semaines qu'un jour pointé vient de rompre.
  #
  # `pointages` : `{ Date => Reports::TimesheetDaySummary::Jour }`, ou `nil`.
  def build_days(events, today: Date.current, fold_creations: false, fold_ancestors: false, pointages: nil)
    etoiles = starred_project_ids
    par_jour = events.group_by { |e| e.created_at.to_date }
    jours = (par_jour.keys | Array(pointages&.keys)).sort.reverse
    groupes = jours.map { |jour| [ jour, par_jour[jour] || [] ] }

    groupes.each_with_index.map do |(jour, evenements), index|
      # Le silence se lit AU-DESSUS d'une journée, et décrit le trou du côté
      # RÉCENT — c'est ainsi qu'il se lit chez eux (« No activity for 4 days »
      # posé au-dessus du 29 juillet, quatre jours avant aujourd'hui). Je l'avais
      # d'abord calculé du côté ancien : le fil annonçait alors « 10 jours » entre
      # le 31 et le 30 juillet. Vu à l'écran, pas dans le test — qui encodait la
      # même erreur que le code.
      plus_recent = index.zero? ? today : groupes[index - 1].first
      { date: jour,
        events: evenements,
        # Combien de personnes ont bougé ce jour-là (leur « 1 person active »).
        actors: evenements.map(&:actor_id).uniq.size,
        # #1030 — et QUI, pour les visages empilés à côté du compte. Le compte
        # reste calculé comme avant (il porte la règle des tranches : il ne
        # compte que la part de la journée arrivée dans CETTE tranche) ; cette
        # liste en est la même matière, non dédoublée en une seconde règle.
        # Les acteurs sont préchargés par `includes(:actor)` — pas de N+1.
        people: evenements.map(&:actor).uniq,
        # Jours pleins sans rien entre cette journée et la suivante vers le haut.
        # En tête de fil, c'est le temps écoulé depuis la dernière activité.
        silence: (plus_recent - jour).to_i - (index.zero? ? 0 : 1),
        subjects: group_by_subject(evenements, fold_creations: fold_creations),
        # Le pointage du jour — `nil` partout où l'appelant n'en a pas demandé
        # (« Mon activité »), `nil` aussi sur une journée sans heures.
        pointage: pointages&.[](jour),
        wrap_up: wrap_up(evenements, starred_ids: etoiles, fold_ancestors: fold_ancestors) }
    end
  end

  # « Completely revamped activity view » (Basecamp 5) : la frise se lit PAR
  # SUJET. Trois commentaires sur le même message font trois lignes identiques à
  # l'œil — le fil radote alors qu'il s'est passé UNE chose. Les événements
  # consécutifs d'une même journée qui portent sur le même recording se replient
  # donc en un bloc (« 3 commentaires sur « Point météo » »). CONSÉCUTIFS
  # seulement : si un autre sujet s'intercale, deux blocs — le fil reste
  # chronologique, on ne téléporte pas un événement à travers la journée.
  #
  # La clé est la paire (target_type, target_id) portée par l'Event lui-même :
  # elle survit à la disparition de la cible, là où grouper par `target` (nil)
  # aurait confondu tous les sujets disparus en un seul. Sans target_id, pas de
  # sujet — donc pas de regroupement.
  def group_by_subject(events, fold_creations: false)
    events.chunk_while do |a, b|
      meme_sujet?(a, b) || (fold_creations && meme_fournee?(a, b))
    end
  end

  def meme_sujet?(a, b)
    a.target_id.present? && a.target_id == b.target_id && a.target_type == b.target_type
  end

  # #742 — la FOURNÉE : des créations consécutives du même type, par la même
  # personne, dans le même projet. C'est ce que Basecamp écrit « added 2 to-dos »
  # sur son écran My Activity — on jette rarement UNE tâche, et le fil radotait
  # une ligne par tâche là où il s'est passé un geste.
  #
  # Réservé à « Mon activité » (`fold_creations`) : l'écran Activité du hub reste
  # tel quel (périmètre de #742), et il mêle de toute façon plusieurs acteurs, où
  # le repli dirait moins de choses.
  def meme_fournee?(a, b)
    a.action == "created" && b.action == "created" &&
      a.actor_id == b.actor_id && a.bucket_id == b.bucket_id &&
      a.target_type == b.target_type && recordable_type_of(a) == recordable_type_of(b)
  end

  def recordable_type_of(event)
    event.target.is_a?(Recording) ? event.target.recordable_type : nil
  end
end
