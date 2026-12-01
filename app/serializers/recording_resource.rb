class RecordingResource
  include Alba::Resource

  root_key :recording, :recordings

  # #1063 (ISC-968 c) — UNE PERSONNE, TELLE QUE L'API LA REND.
  #
  # `name` reste le NOM COMPLET : `User#display_name` rend désormais le prénom,
  # et le laisser ici ferait renvoyer « Michael » à terranova-cli là où il lisait
  # « Michael Brasseur » — sans qu'aucun appel n'échoue, donc sans que personne ne
  # s'en aperçoive. `first_name` / `last_name` sont AJOUTÉS à côté.
  #
  # Une lambda et non trois littéraux recopiés : les assignés, les organisateurs
  # et les participants rendaient chacun leur hash, et c'est exactement la forme
  # de recopie qui laisse la fuite revenir par une seule des trois portes.
  PERSONNE = ->(user) { { id: user.id, name: user.full_name, first_name: user.first_name, last_name: user.last_name } }

  # `spotlighted_at` / `spotlighted_by_id` (#1062, ISC-963) : l'état voyage par
  # l'API comme le reste de la spine — un client qui liste les recordings d'un
  # projet sait lesquels sont mis en avant, et dans quel ordre (l'horodatage EST
  # l'ordre), sans un second appel.
  attributes :id, :recordable_type, :title, :status, :position,
             :bucket_id, :parent_id, :creator_id, :created_at, :updated_at,
             :spotlighted_at, :spotlighted_by_id

  # ISC-585 — le corps riche, en HTML tel que stocké (les hrefs survivent, un
  # rendu texte brut les effacerait — la sonde « zéro lien notion » les lit).
  # Présent sur tout recordable à corps ActionText, absent des autres.
  attribute :body, if: proc { |recording| recording.recordable.respond_to?(:rich_text_body) } do |recording|
    recording.recordable.body&.body&.to_html
  end

  # 2026-10-13 — the FILES of a rich body: what was dropped into a document
  # (« Présentation commentée.pdf ») lives in the HTML as an ActionText
  # attachment, readable by nobody outside the screen. Each one comes out with
  # the same block as an Upload (`FileDownload`). Empty array when the body has
  # none — the key says « rich body », the array says what it carries.
  attribute :attachments, if: proc { |recording| recording.recordable.respond_to?(:rich_text_body) } do |recording|
    content = recording.recordable.body&.body
    next [] if content.blank?

    content.attachables.grep(ActiveStorage::Blob).uniq.map { |blob| FileDownload.payload(blob) }
  end

  # 2026-10-13 — the file of an Upload: metadata and a signed, expiring
  # `download_url` another server can fetch without a token. Null when the
  # upload has no file attached (legacy rows).
  attribute :file, if: proc { |recording| recording.recordable_type == "Upload" } do |recording|
    upload = recording.recordable
    FileDownload.payload(upload.file.blob) if upload.file.attached?
  end

  # v2 (onglet Documents) : la légende d'un fichier, que la carte v1 affiche
  # sous son nom. Null quand il n'y en a pas.
  attribute :caption, if: proc { |recording| recording.recordable_type == "Upload" } do |recording|
    recording.recordable.caption.presence
  end

  # 2026-10-13 — a cloud link said only its title through the API; the URL is
  # the whole point of the item, and listing a vault without it lists nothing.
  attribute :cloud_link, if: proc { |recording| recording.recordable_type == "CloudLink" } do |recording|
    link = recording.recordable
    { url: link.url, service: link.service }
  end

  attribute :counts do |recording|
    {
      comments: recording.comments.size,
      boosts: recording.boosts.size,
      subscriptions: recording.subscriptions.size
    }
  end

  # Qui a consulté un message (2026-10-09) — la même lecture que l'écran
  # (`RecordingReaders`, auteur et Nova exclus). Seulement sur la lecture d'UN
  # recording (`params[:detail]`) : sur une liste de cent messages, ce serait
  # deux requêtes de plus par ligne pour une information qu'on ne lit qu'à
  # l'ouverture.
  attribute :readers, if: proc { |recording| params[:detail] && recording.recordable_type == "Message" } do |recording|
    lecteurs = RecordingReaders.new(recording)
    {
      seen: lecteurs.vus.map { |l| PERSONNE.call(l.user).merge(first_seen_at: l.first_seen_at, last_seen_at: l.last_seen_at) },
      not_seen: lecteurs.pas_vus.map { |user| PERSONNE.call(user) }
    }
  end

  # Un recording Todo porte de quoi construire une liste de tâches SANS second appel
  # par tâche : échéance, complétion, assignés (ids + noms). Absent des autres types.
  attribute :todo, if: proc { |recording| recording.recordable_type == "Todo" } do |recording|
    todo = recording.recordable
    {
      due_on: todo.due_on,
      completed: todo.completed,
      completed_at: todo.completed_at,
      assignees: todo.assignees.map { |user| PERSONNE.call(user) },
      # #600 — « Quand c'est fait » : les ids suffisent (les noms se lisent déjà
      # dans les membres du projet), et ils rendent le PATCH idempotent.
      completion_watcher_ids: todo.completion_watcher_ids,
      # #601 — « Répéter ». `series_id` porte l'id du RECORDING de la série (pas
      # celui du Todo) : c'est l'identifiant que la spine manipule partout ailleurs.
      recurrence: todo.recurrence,
      recurrence_config: todo.recurrence_config,
      recurrence_until: todo.recurrence_until,
      recurrence_role: todo.recurrence_role,
      series_id: todo.series_parent&.recording&.id
    }
  end

  # 2026-10-24 — une page du Playbook : son statut, ses auteurs (dans l'ordre),
  # page clé et date de révision. Le corps sort dans `body`, comme pour tous.
  attribute :playbook_page, if: proc { |recording| recording.recordable_type == "PlaybookPage" } do |recording|
    page = recording.recordable
    { status: page.status, position: page.position, key_page: page.key_page, review_on: page.review_on,
      authors: page.authors.map { |u| { id: u.id, name: u.display_name } } }
  end

  # 2026-10-24 — un chapitre du Playbook : sa position et ses co-auteurs.
  attribute :playbook_chapter, if: proc { |recording| recording.recordable_type == "PlaybookChapter" } do |recording|
    chapitre = recording.recordable
    { position: chapitre.position, description: chapitre.description.to_s,
      coauthors: chapitre.coauthors.map { |u| { id: u.id, name: u.display_name } } }
  end

  # 2026-10-27 — une rétrospective : tous les champs de la trame, ses post-its
  # (texte = titre de leur recording) et ses actions (des tâches du projet).
  attribute :retrospective, if: proc { |recording| recording.recordable_type == "Retrospective" } do |recording|
    retro = recording.recordable
    {
      kind: retro.kind, held_on: retro.held_on, follow_up_on: retro.follow_up_on,
      facilitator: retro.facilitator && { id: retro.facilitator.id, name: retro.facilitator.display_name },
      project_sheet: retro.project_sheet, aar: retro.aar, checklist: retro.checklist,
      follow_up_observations: retro.follow_up_observations,
      **Retrospective::TEXT_FIELDS.index_with { retro.public_send(_1) }.symbolize_keys,
      notes: retro.notes.map { |n| { id: n.id, kind: n.recordable.kind, text: n.title, votes_count: n.recordable.votes_count, creator_id: n.creator_id } },
      actions_list_id: retro.actions_list_id,
      actions: retro.actions.map { |a| { id: a.id, title: a.title, completed: a.recordable.completed?, due_on: a.recordable.due_on,
                                         assignee_ids: a.recordable.assignees.map(&:id) } }
    }
  end

  # 2026-10-27 — un post-it de rétro : où il est collé et ses votes.
  attribute :retro_note, if: proc { |recording| recording.recordable_type == "RetroNote" } do |recording|
    note = recording.recordable
    { kind: note.kind, votes_count: note.votes_count, voter_ids: note.voter_ids }
  end

  # ISC-1137 (#1181) — une demande du Terranova Builder : ce qu'elle ajoute au
  # recording, en un seul appel. Le contexte de capture y figure parce que c'est
  # précisément ce qu'un agent lit pour comprendre d'où part la demande.
  #
  # `builder_notes` est la SEULE zone réservée du Builder (spec : « jamais un fil
  # parallèle ») : elle ne sort que pour un porteur de jeton qui a le grant
  # `builder`. La garde est ici, dans ce qui SÉRIALISE, et non dans le
  # contrôleur — sinon la prochaine route qui rend un recording l'oublierait.
  attribute :builder_request, if: proc { |recording| recording.recordable_type == "BuilderRequest" } do |recording|
    demande = recording.recordable
    champs = {
      kind: demande.kind, status: demande.status,
      page_url: demande.page_url, route: demande.route, screen: demande.screen,
      interface: demande.interface, origin_hub_id: demande.origin_hub_id,
      votes_count: demande.votes_count, status_changed_at: demande.status_changed_at,
      declined_reason: demande.declined_reason, merged_into_id: demande.merged_into_id,
      author_resolution: demande.author_resolution, delivered_at: demande.delivered_at,
      github_issue_number: demande.github_issue_number, github_issue_url: demande.github_issue_url
    }
    # ISC-1163 (#1184) — L'HISTOIRE DU STATUT, telle que la frise la lit.
    #
    # Dérivée de l'ACTIVITÉ de la spine (`Event`), jamais d'une table de statuts
    # (D6) : un client qui la rend n'a rien à réconcilier, et l'historique ne
    # peut pas diverger de ce que l'écran affiche puisque c'est la même source.
    champs[:status_history] = demande.status_history.map do |event|
      details = event.details.is_a?(Hash) ? event.details : {}
      { from: details["from"], to: details["to"], at: event.created_at,
        by_id: event.actor_id, note: details["note"] }
    end
    champs[:delivered_revision] = demande.delivered_revision
    champs[:resolved_at] = demande.resolved_at
    # ISC-1180 (#1186) — L'ÉTAT DE LA FABRICATION. `github_issue_number` et
    # `github_issue_url` sortaient déjà depuis B1 ; ce qui manquait, c'est de
    # quoi SUIVRE : quelle PR, et quand on a regardé pour la dernière fois.
    # Aucun jeton, aucune URL authentifiée — le dépôt est privé, et ces champs
    # ne servent qu'à savoir où en est le travail.
    champs[:github_pr_number] = demande.github_pr_number
    champs[:github_synced_at] = demande.github_synced_at
    # ISC-1154 (#1183) — ce qu'un client a besoin de savoir pour rendre un bouton
    # et une ligne SANS second appel : les étiquettes, si le porteur a voté, et
    # combien sont derrière. `voters_count` double `votes_count` à dessein — le
    # premier est le nom du CONCEPT côté Builder, le second celui de la colonne,
    # et renommer la colonne aurait cassé les clients de B1.
    champs[:tags] = demande.tags.map(&:name).sort
    champs[:voted] = demande.voted_by?(Current.user)
    champs[:voters_count] = demande.votes_count
    champs[:builder_notes] = demande.builder_notes&.body&.to_html if Current.user&.builder?
    champs
  end

  # ISC-931 (#1051) — le rattachement d'une photo : ce qu'il montre, et de quel
  # côté. L'identifiant Immich sort tel quel (c'est la clé de la photo dans
  # l'album, la seule que Terranova connaisse), et le SUJET sort nommé —
  # `subject_recording_id` seul obligerait tout appelant à faire un second appel
  # pour savoir de quel pommier on parle.
  attribute :worksite_photo_link, if: proc { |recording| recording.recordable_type == "WorksitePhotoLink" } do |recording|
    lien = recording.recordable
    { asset_id: lien.asset_id,
      subject_recording_id: lien.subject_recording_id,
      subject_type: lien.subject_recording&.recordable_type,
      subject_label: lien.subject_label,
      subject_active: lien.subject_recording&.status == "active" }
  end

  # #1325 (ISC-1377) — LES FONDS DE PLAN D'UNE SCÈNE, EN LECTURE.
  #
  # Un fond n'est PAS un recordable (c'est un réglage de la scène, comme la
  # calibration) : il n'entre donc pas dans `Recording.recordable_types` et
  # l'API ne le crée pas. Mais un client qui lit une scène doit pouvoir dire
  # laquelle des images il regarde et où elle se pose — d'où cette lecture, sur
  # le recording `Concept` qui les porte.
  #
  # L'écriture (téléverser, poser, supprimer) reste HORS PÉRIMÈTRE : déposer une
  # ortho de 15 ha passe par l'éditeur, qui fabrique la variante d'affichage dans
  # la requête. Une porte d'API qui accepterait le blob sans ce travail servirait
  # l'original au premier affichage, et c'est précisément le défaut mesuré en
  # production (une minute d'attente sur une ortho de 72 Mo).
  attribute :concept, if: proc { |recording| recording.recordable_type == "Concept" } do |recording|
    scene = recording.recordable
    { default_background_id: scene.default_background_id,
      backgrounds: scene.backgrounds.map do |background|
        { id: background.id, name: background.display_name,
          default: background.id == scene.default_background_id,
          position: background.position,
          pose: background.pose_state.merge("rotation" => background.rotation.to_f),
          # L'URL de la variante ALLÉGÉE, jamais celle du blob : ce ne sont pas
          # les mégaoctets qui coûtent au client, ce sont les pixels décodés.
          display_url: (Rails.application.routes.url_helpers.rails_representation_path(background.source(:display), only_path: true) if background.image.attached?) }
      end }
  end

  # 1100 §4.7 — un commentaire dit sa nature : interne, ou réponse partie par
  # email à l'expéditeur du forward parent (le destinataire se dérive du
  # parent, jamais d'ici).
  attribute :comment, if: proc { |recording| recording.recordable_type == "Comment" } do |recording|
    { kind: recording.recordable.kind }
  end

  # ISC-602 — le calque de croquis : ses traits vectoriels, tels que stockés
  # (points normalisés 0..1 + pression) — de quoi rejouer ou archiver le dessin.
  # #752 — `kind` dit d'où vient le trait : la main (`sketch`) ou un arpentage
  # GPS converti (`track`).
  attribute :sketch_layer, if: proc { |recording| recording.recordable_type == "SketchLayer" } do |recording|
    { name: recording.recordable.name, kind: recording.recordable.kind,
      strokes: recording.recordable.strokes }
  end

  # ISC-1383 (#1324) — LE PLANT POSÉ SUR LE PLAN. L'écriture acceptait déjà
  # `diameter_cm` (le houppier attendu) depuis l'import legacy ; la lecture, elle,
  # ne rendait RIEN — un client pouvait poser un houppier sans jamais pouvoir le
  # relire. La garde des 50 m vit au modèle, donc cette porte-ci se fait refuser
  # exactement comme le panneau.
  attribute :plant_marker, if: proc { |recording| recording.recordable_type == "PlantMarker" } do |recording|
    m = recording.recordable
    { x: m.x.to_f, y: m.y.to_f, number: m.number, diameter_cm: m.diameter_cm,
      species_name: m.species_name, palette_item_id: m.palette_item_id }
  end

  # T7c (ISC-504) — la version du plan : type, note, métriques (le snapshot
  # complet reste servi par le geste de restauration, pas par la liste).
  attribute :design_version, if: proc { |recording| recording.recordable_type == "DesignVersion" } do |recording|
    v = recording.recordable
    { kind: v.kind, note: v.note, metrics: v.metrics }
  end

  # ISC-1392 (#1326) — la carte publique : son adresse, la version qu'elle sert,
  # ses réglages, et si elle est encore en ligne. De quoi publier et vérifier
  # depuis le CLI sans ouvrir l'éditeur.
  attribute :plan_publication, if: proc { |recording| recording.recordable_type == "PlanPublication" } do |recording|
    p = recording.recordable
    { slug: p.slug, url: p.public_url, design_version_id: p.design_version_id,
      settings: p.settings, published_at: p.published_at, unpublished_at: p.unpublished_at,
      active: p.active? }
  end

  # 7b.4-V1.x T1 — l'amont : l'analyse de site (sections + avancement), la
  # méthodologie (nœud coché), l'entrevue, la note géolocalisée, l'échantillon.
  attribute :site_analysis, if: proc { |recording| recording.recordable_type == "SiteAnalysis" } do |recording|
    a = recording.recordable
    { sections: a.sections, water_access: a.water_access, completion_percent: a.completion_percent }
  end

  attribute :methodology_item, if: proc { |recording| recording.recordable_type == "MethodologyItem" } do |recording|
    m = recording.recordable
    { node_key: m.node_key, status: m.status, notes: m.notes }
  end

  attribute :interview, if: proc { |recording| recording.recordable_type == "Interview" } do |recording|
    i = recording.recordable
    { responses: i.responses, notes: i.notes, answered_count: i.answered_count }
  end

  attribute :observation_note, if: proc { |recording| recording.recordable_type == "ObservationNote" } do |recording|
    n = recording.recordable
    { body: n.body, captured_at: n.captured_at, latitude: n.latitude&.to_f, longitude: n.longitude&.to_f }
  end

  attribute :soil_sample, if: proc { |recording| recording.recordable_type == "SoilSample" } do |recording|
    s = recording.recordable
    { depth_cm: s.depth_cm, lab_status: s.lab_status, location_label: s.location_label,
      pollutant_flag: s.pollutant_flag, results: s.results }
  end

  # T3 (D7) — le devis : son état, ses dates, ses montants CALCULÉS (jamais
  # saisis) et l'aveu quand ils viennent du legacy plutôt que des lignes.
  #
  # #1160 — LA LECTURE DIT CE QUE LES GESTES ONT FAIT. Trois champs manquaient
  # pour relire une acceptation (`accepted_via`, `accepted_by_name`) et pour
  # savoir si le geste d'envoi est encore ouvert (`sendable`) ; `empty` est
  # l'avertissement de l'écran (rien à proposer) ; les `lines` évitent un second
  # appel par devis à qui veut afficher l'offre.
  attribute :quote, if: proc { |recording| recording.recordable_type == "Quote" } do |recording|
    q = recording.recordable
    { version: q.version, status: q.status, vat_rate: q.vat_rate,
      sent_on: q.sent_on, accepted_on: q.accepted_on, accepted_via: q.accepted_via,
      accepted_by_name: q.accepted_by_name, valid_until: q.valid_until,
      subtotal_cents: q.subtotal_cents, vat_cents: q.vat_cents, total_cents: q.total_cents,
      amounts_from_legacy: q.from_legacy_amounts?, revenue_id: q.revenue_id,
      sendable: q.sendable?, empty: q.empty?,
      lines: q.lines.map do |l|
        { description: l.description, quantity: l.quantity.to_f, unit: l.unit,
          unit_price_cents: l.unit_price_cents, position: l.position }
      end }
  end

  attribute :quote_line, if: proc { |recording| recording.recordable_type == "QuoteLine" } do |recording|
    l = recording.recordable
    { description: l.description, quantity: l.quantity.to_f, unit: l.unit,
      unit_price_cents: l.unit_price_cents, total_cents: l.total_cents, position: l.position }
  end

  # T9 (ISC-533) — le suivi de vie.
  attribute :plant_record, if: proc { |recording| recording.recordable_type == "PlantRecord" } do |recording|
    r = recording.recordable
    { status: r.status, health_score: r.health_score, notes: r.notes,
      plant_marker_id: r.plant_marker_id, palette_item_id: r.palette_item_id }
  end

  attribute :intervention, if: proc { |recording| recording.recordable_type == "Intervention" } do |recording|
    i = recording.recordable
    { happened_on: i.happened_on, kind: i.kind, notes: i.notes, plant_record_id: i.plant_record_id }
  end

  attribute :follow_up_visit, if: proc { |recording| recording.recordable_type == "FollowUpVisit" } do |recording|
    v = recording.recordable
    { happened_on: v.happened_on, kind: v.kind, notes: v.notes }
  end

  # T7a (ISC-501) — le commentaire ancré au plan : corps, ancre, résolution.
  attribute :annotation, if: proc { |recording| recording.recordable_type == "Annotation" } do |recording|
    a = recording.recordable
    { body: a.body, x: a.x.to_f, y: a.y.to_f, resolved: a.resolved? }
  end

  # 1051 — une question de check-in porte son rendez-vous complet (cadence,
  # heure, pause) et sa sélection d'interrogés — vide = tout le projet. C'est
  # la surface API de QuestionParticipant (annexe exposée via son recording).
  #
  # #1141 — et `askable`, la réponse à « pourquoi cette question ne part-elle
  # plus ? ». `paused` seul ne suffit pas à l'expliquer : une question non mise
  # en pause se tait aussi quand son outil est éteint dans le projet, masqué par
  # le produit ou éteint par le hub, ou quand le projet est archivé. Calculé,
  # jamais stocké — c'est la même règle que celle du job, lue au même endroit.
  attribute :question, if: proc { |recording| recording.recordable_type == "Question" } do |recording|
    question = recording.recordable
    {
      frequency: question.frequency,
      ask_hour: question.ask_hour,
      paused: question.paused,
      askable: question.askable?,
      participant_ids: QuestionParticipant.where(question_recording_id: recording.id).pluck(:user_id)
    }
  end

  # #1139 — LES HEURES POINTÉES, TELLES QU'UN CLIENT LES RELIT — et la NOTE avec.
  #
  # La création acceptait déjà `description` pour un Timesheet, mais la lecture
  # ne rendait RIEN de la ligne : un client — Nova en premier — pouvait écrire
  # « Semisto Day » sur une ligne sans jamais pouvoir la relire. Écrire ce qu'on
  # ne peut pas vérifier n'est pas une écriture terminée.
  #
  # Les champs de la ligne, et pas un de plus : exactement ceux que
  # `/my/timesheets` rendait déjà, plus les kilomètres, qui vivent sur la ligne
  # depuis #749. Le projet et l'auteur du recording ne sont pas repris — la spine
  # les porte déjà en `bucket_id` et `creator_id`.
  attribute :timesheet, if: proc { |recording| recording.recordable_type == "Timesheet" } do |recording|
    ts = recording.recordable
    {
      user_id: ts.user_id,
      worked_on: ts.worked_on,
      hours: ts.hours.to_f,
      billable: ts.billable,
      # #1242 — le hors-forfait QUALIFIE une heure facturable : `billable` reste
      # vrai, `beyond_package` dit seulement qu'elle dépasse le forfait acheté.
      beyond_package: ts.beyond_package,
      description: ts.description,
      phase: ts.phase,
      kilometers: ts.kilometers
    }
  end

  # ISC-445 — un événement dit s'il a son compte-rendu, et le rend en texte brut.
  # Le drapeau seul permet de lister « les séances sans notes » sans télécharger
  # tous les corps ; le texte évite un second appel quand on veut le lire.
  attribute :event, if: proc { |recording| recording.recordable_type == "ScheduleEntry" } do |recording|
    entry = recording.recordable
    {
      starts_at: entry.starts_at,
      ends_at: entry.ends_at,
      all_day: entry.all_day,
      location: entry.location,
      # ISC-1045 (#1161) — l'ANNULATION, lisible sans la déduire. Le drapeau
      # d'abord (c'est lui qui décide du rendu chez un client), puis qui, quand
      # et pourquoi. `cancelled_by` en PERSONNE comme les organisateurs : un
      # client affiche un nom sans refaire un appel.
      cancelled: entry.cancelled?,
      cancelled_at: entry.cancelled_at,
      cancelled_by: entry.cancelled_by&.then { |u| PERSONNE.call(u) },
      cancellation_reason: entry.cancellation_reason,
      # T9 (ISC-821/822) — LE lien de visio, tel que toute l'app le lit : la
      # première URL du lieu ou des notes. Exposé pour qu'un client n'ait pas à
      # refaire l'extraction sur un champ de texte libre — et parce qu'il est
      # créé par l'API (`POST /recordings/{id}/meeting_link`).
      meeting_url: entry.meeting_url,
      # G1 (ISC-1088, #1172) — LE MIROIR GOOGLE, lisible par jeton. L'état
      # d'abord (c'est lui qui décide du rendu chez un client) : `off` (bascule
      # éteinte ou Google pas branché), `pending`, `synced`, `failed`.
      # L'identifiant ensuite, pour qui veut retrouver l'événement là-bas.
      google_sync_state: entry.google_sync_state,
      google_event_id: entry.google_event_id,
      documented: entry.documented?, # ISC-446 — résumé OU page liée
      minutes_written: entry.minutes?,
      minutes: (entry.minutes.body.to_plain_text if entry.minutes?),
      # T8 (ISC-815/822) — QUI a écrit le compte rendu. `minutes_by_nova` est le
      # badge de l'écran servi tel quel : vrai seulement si Nova l'a écrit ET
      # que personne ne l'a retouché depuis. Le gabarit appliqué est recopié à
      # la rédaction — il survit à un gabarit renommé six mois plus tard.
      minutes_by_nova: entry.nova_minutes?,
      minutes_written_at: entry.nova_minutes_at,
      minutes_template: entry.nova_minutes_template,
      # Michael, 2026-10-26 — SUR QUOI Nova a rédigé (audio, retranscription,
      # notes par point d'ordre du jour, notes personnelles, actions, fil), figé
      # à la rédaction ; et la dernière main humaine passée dessus.
      minutes_sources: entry.nova_minutes_sources,
      minutes_edited_by: entry.minutes_edited_by&.then { |u| PERSONNE.call(u) },
      minutes_edited_at: entry.minutes_edited_at,
      # ISC-1091 (#1173) — LE RÉSUMÉ NARRATIF, écrit par Nova en même temps que
      # le compte rendu. C'est ce que « La dernière fois » raconte à l'édition
      # SUIVANTE. `null` quand il n'y en a pas : le repli déterministe vit dans
      # `MeetingRecap`, donc sur `/last_time`, pas ici — ce champ dit ce qui est
      # STOCKÉ, jamais ce qui est calculé.
      recap_summary: entry.recap_summary,
      recap_summary_at: entry.recap_summary_at,
      # #746 — qui organise. Exposé en ids ET en noms : l'écriture prend les ids
      # (`organizer_ids`), la lecture d'un client veut afficher des noms sans
      # refaire un appel par personne.
      organizers: entry.organizers.map { |u| PERSONNE.call(u) },
      # Phase 12 T1 (ISC-822) — le type de réunion (id + nom, nil sans type) et
      # le statut manuel : deux horodatages nus, l'état s'en dérive côté client
      # comme côté écran (à venir / en cours / terminée).
      meeting_type: entry.meeting_type&.then { |mt| { id: mt.id, name: mt.name } },
      meeting_started_at: entry.meeting_started_at,
      meeting_ended_at: entry.meeting_ended_at,
      # T3 (ISC-828/822) — le point courant (id + depuis quand : le client
      # calcule « X min / Y prévues » comme l'écran) et les PRÉSENTS RÉELS —
      # vus pendant que la réunion tournait (ISC-820), ids ET noms comme les
      # organisateurs.
      # ISC-1261 (#1255) — LE MODE RÉUNION. Le drapeau décide du rendu chez un
      # client comme il décide de celui de la fiche : hors mode, l'ordre du
      # jour, le statut et le compte rendu ne sont pas des surfaces à offrir —
      # et les endpoints de réunion répondent 422 `not_a_meeting`.
      meeting_mode: entry.meeting_mode?,
      current_agenda_item_id: entry.current_agenda_item_id,
      current_agenda_item_since: entry.current_agenda_item_since,
      attendees: entry.attended_users.map { |u| PERSONNE.call(u) },
      # #1140 — de quoi PRÉPARER un pointage collectif sans second appel : les
      # invités (les présents relevés sont déjà là, juste au-dessus) et la durée
      # de l'événement en minutes — nil pour une journée entière ou sans heure
      # de fin, exactement comme l'écran laisse alors le champ vide.
      participants: entry.participants.map { |u| PERSONNE.call(u) },
      duration_minutes: entry.event_duration_minutes,
      # 2026-11-02 — « Répéter », comme pour les to-dos (#601) : sans le rôle, une
      # règle de série (`series`) et sa première occurrence (`instance`) sortaient
      # identiques de l'API. `series_id` porte l'id du RECORDING de la série.
      recurrence: entry.recurrence,
      recurrence_until: entry.recurrence_until,
      recurrence_role: entry.recurrence_role,
      series_id: entry.series_parent&.recording&.id
    }
  end
end
