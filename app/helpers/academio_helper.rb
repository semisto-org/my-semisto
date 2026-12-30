module AcademioHelper
  # LA NAVIGATION D'ACADEMY (2026-10-28, Michael) — des ONGLETS, et sous
  # chaque onglet qui en a plusieurs, des onglets SECONDAIRES du même style
  # partout. « Aujourd'hui » et la « Saison » ont disparu (la frise monte en
  # tête d'Activités, le calendrier global prendra le relais) ; le Carnet
  # redevient un onglet, « Idées » ; « Argent » et « Remplissage » se rangent
  # sous « Reporting » ; « Réglages » devient un onglet comme les autres.
  #
  # Une page déclare UNE clé (`current`) : soit un onglet sans sous-onglets,
  # soit un sous-onglet — l'onglet qui l'abrite s'en déduit.
  ACADEMIO_TABS = {
    activities: { icon: "graduation", subs: %i[activities types experience] },
    tasks: { icon: "check-square" },
    contacts: { icon: "users", subs: %i[participants facilitators venues directory] },
    ideas: { icon: "lightbulb" },
    reporting: { icon: "bar-chart", subs: %i[finances filling channels] },
    documents: { icon: "folder" },
    # Places stay under Annuaire (`venues`). The page itself remains at /app/academy/settings/venues.
    settings: { icon: "settings", subs: %i[promo_codes gift_vouchers] }
  }.freeze
  ACADEMIO_ACCENT = "#b01a19".freeze # la grenade du pôle Academy
  # Colonnes de la liste des sessions (en-tête et lignes partagent la grille) :
  # dates · activité · inscrits · lieu · workflow. Empilées sous lg.
  ACTIVITY_LIST_GRID = "grid-cols-1 lg:grid-cols-[10.5rem_minmax(0,2.2fr)_8rem_minmax(0,1fr)_minmax(0,1.8fr)]".freeze

  # Workflow (2026-10-28) — une couleur par genre de chose créée : tâche,
  # email, événement. Les mêmes dans l'éditeur et dans le formulaire.
  WORKFLOW_CHIP_CLASSES = {
    "task" => "bg-loam-100 text-loam-800",
    "email" => "bg-brand-50 text-brand-700",
    "event" => "bg-humus-50 text-humus-700"
  }.freeze

  def workflow_chip_class(kind) = WORKFLOW_CHIP_CLASSES.fetch(kind.to_s, WORKFLOW_CHIP_CLASSES["task"])

  # Le pictogramme de chaque chose qu'une étape crée (toile du workflow).
  WORKFLOW_KIND_ICONS = {
    "task" => '<polyline points="20 6 9 17 4 12"/>',
    "email" => '<rect x="3" y="5" width="18" height="14" rx="2"/><polyline points="3 7 12 13 21 7"/>',
    "event" => '<rect x="3" y="4" width="18" height="17" rx="2"/><line x1="16" y1="2" x2="16" y2="6"/><line x1="8" y1="2" x2="8" y2="6"/><line x1="3" y1="10" x2="21" y2="10"/>'
  }.freeze

  def workflow_kind_icon(kind, size: 12)
    paths = WORKFLOW_KIND_ICONS.fetch(kind.to_s, WORKFLOW_KIND_ICONS["task"])
    tag.svg(paths.html_safe, width: size, height: size, viewBox: "0 0 24 24", fill: "none", stroke: "currentColor",
            "stroke-width": 2, "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": true, class: "flex-none")
  end

  # « 9 étapes · 12 tâches · 5 emails · 2 événements »
  def workflow_counts(steps)
    actions = steps.flat_map(&:actions)
    [ t("academio.workflow.counts.steps", count: steps.size),
      *WorkflowAction::KINDS.map { |k| t("academio.workflow.counts.#{k}", count: actions.count { |a| a.kind == k }) } ].join(" · ")
  end

  # L'état d'une échéance du workflow d'une session : pastille et couleur.
  WORKFLOW_RUN_BADGES = {
    "planned" => "bg-loam-100 text-loam-700",
    "done" => "bg-success-50 text-success-700",
    "review" => "bg-humus-100 text-humus-800",
    "blocked" => "bg-danger-50 text-danger-700",
    "failed" => "bg-danger-50 text-danger-700",
    "suspended" => "bg-loam-100 text-loam-500",
    "skipped" => "bg-loam-100 text-loam-500",
    "missed" => "bg-loam-100 text-loam-500",
    "task_open" => "bg-humus-100 text-humus-800",
    "task_removed" => "bg-loam-100 text-loam-500"
  }.freeze

  def workflow_run_badge_class(run) = WORKFLOW_RUN_BADGES.fetch(run.display_status, WORKFLOW_RUN_BADGES["planned"])

  def workflow_run_status_label(run) = t("academio.workflow.session.statuses.#{run.display_status}")

  # « sam. 14 nov. · 9h » ; sans date, ce qu'on attend pour en avoir une.
  def workflow_run_when(run)
    return t("academio.workflow.session.waiting.#{run.step&.anchor == 'published' ? 'published' : 'dates'}") if run.due_at.nil?

    time = run.due_at.in_time_zone
    hour = "#{time.hour}h#{format('%02d', time.min) unless time.min.zero?}"
    "#{l(time.to_date, format: :workflow_run)} · #{hour}"
  end

  # L'onglet qui abrite une clé de page.
  def academio_tab_for(key)
    return key if ACADEMIO_TABS.key?(key) && ACADEMIO_TABS[key][:subs].nil?

    ACADEMIO_TABS.find { |_, tab| Array(tab[:subs]).include?(key) }&.first || key
  end

  def academio_subtabs_for(key)
    ACADEMIO_TABS.dig(academio_tab_for(key), :subs) || []
  end

  # LE FIL D'ARIANE D'ACADEMY (2026-10-28) : « Academy › onglet › parents ».
  # Le titre de la page courante n'y figure jamais : l'onglet allumé le dit.
  def academio_crumbs(section, *parents)
    tab = academio_tab_for(section)
    [ [ t("interface.academio"), academio_root_path ],
      [ t("academio.tabs.#{tab}"), academio_section_path(tab) ], *parents ]
  end

  # La barre d'une FICHE d'Academy — les pages qui ne montent pas
  # `academio/_header` (formulaires d'édition, fiche de contact). Elle pose
  # aussi la couleur du pôle sur le bord du panneau, comme le fait l'en-tête.
  def academio_perma_toolbar(section, *parents, actions: nil)
    content_for :pole_color, ACADEMIO_ACCENT unless content_for?(:pole_color)
    perma_toolbar crumbs: academio_crumbs(section, *parents), actions: actions
  end

  # Une SESSION Academy est techniquement un projet, mais l'espace Academy est
  # distinct de « Projets » (Michael, 2026-10-28) : ses pages n'ont PAS de barre
  # — ni fil qui remonte au projet, ni ··· « Copier le lien ». L'en-tête de
  # session (lien vers l'activité, onglets, Réglages) fait ce travail. Un outil
  # Formation posé sur un projet ordinaire garde sa barre.
  def session_perma_toolbar(project, **options)
    perma_toolbar(**options) unless project.academy?
  end

  # Un onglet mène à son premier sous-onglet.
  def academio_section_path(section)
    section = ACADEMIO_TABS.dig(section, :subs)&.first || section
    case section
    when :activities then academio_activities_path
    when :types then academio_types_path
    when :experience then academio_experience_slots_path
    when :participants, :contacts then academio_participants_path
    when :facilitators then academio_facilitators_path
    when :venues then academio_venues_path
    when :directory then academio_contacts_path
    when :tasks then academio_tasks_path
    when :ideas then academio_ideas_path
    when :finances then academio_finances_path
    when :filling then academio_reporting_path
    when :channels then "/app/academy/reporting/channels" # 2026-12-24 : écran v2 seulement
    when :documents then academio_documents_path
    when :locations then academio_locations_path
    when :promo_codes then academio_promo_codes_path
    when :gift_vouchers then "/app/academy/gift-vouchers" # 2026-12-09 : écran v2 seulement
    end
  end

  # OÙ VIT UNE FORMATION — ISC-840. Depuis l'epic #1013, une activité s'ouvre sur
  # la page de son outil « Formation », dans le projet (shell Projecto) : les
  # cartes d'Academio (liste, planning, reporting, bilan) mènent toutes ici.
  #
  # Repli sur la page du projet quand l'outil n'est pas installé — un projet
  # `kind: academy` peut naître sans lui. Mieux vaut la page du projet, d'où
  # l'outil est visible, qu'un lien mort ou qu'une installation déclenchée par un
  # simple regard (un GET n'écrit pas).
  #
  # Les CONTRÔLEURS y accèdent par `helpers.training_path(...)` : une seule
  # définition, pas une par porte.
  #
  # Refonte, étape 6 (2026-10-17) — une session s'ouvre sur son onglet
  # « Aperçu » (design « Périmètre de Terranova », écran 2), plus sur la liste
  # des inscrit·es, qui reste à un onglet.
  #
  # v2 (2026-12) — l'Aperçu vit dans l'app React : on y mène.
  def training_path(activity)
    root = activity.training_root
    root ? academy_session_v2_path(root, "overview") : project_path(activity)
  end

  # v2 : l'adresse d'un écran React d'une session (`/app/academy/sessions/:id/…`,
  # `:id` = le recording de la ParticipantList). `onglet` nil = « Inscrit·es ».
  # Ces écrans portent la même garde que leurs pages v1 (l'outil Formation).
  def academy_session_v2_path(list, onglet = nil, **query)
    chemin = +"/app/academy/sessions/#{list.id}"
    chemin << "/#{onglet}" if onglet
    chemin << "?#{query.to_query}" if query.any?
    chemin
  end

  # Les inscrit·es d'une session : là où mène un geste qui porte sur les
  # personnes (relancer un acompte, proposer une place libérée).
  def training_inscrits_path(activity)
    root = activity.training_root
    root ? academy_session_v2_path(root) : project_path(activity)
  end

  # 2026-10-27 (demande de Mohammad) — depuis la fiche d'une personne, son
  # échéancier se gère là où il vit : la ligne de son inscription dans la
  # formation, « Encaisser » déplié (`?collect=`, lu par l'écran v2 de la session).
  # participation : un `Academio::PeopleHistory::Participation`.
  def academio_collect_path(participation)
    root = participation.project.training_root
    return project_path(participation.project) unless root

    academy_session_v2_path(root, collect: participation.recording.id)
  end

  # #1016 (ISC-853) — l'ORDRE dans lequel se lisent les réponses du formulaire
  # public. `Participant#form_data` est un jsonb : PostgreSQL n'y conserve pas
  # l'ordre d'insertion des clés (il les range par longueur puis par octets). Une
  # boucle naïve rendrait donc les réponses dans un ordre arbitraire, différent du
  # formulaire rempli. L'ordre est celui de `Public::InscriptionsController#form_params` ;
  # toute clé inconnue (formulaire enrichi plus tard, import) est rendue à la
  # suite, jamais perdue.
  FORM_DATA_ORDER = %w[
    contact_name email phone pricing participant_category_id pack_ids
    carpooling departure_city departure_postal_code departure_country
    photo_consent remarks membership_opt_in newsletter_opt_in
    terms terms_version payment_type payment_method companion_of
  ].freeze

  # Les réponses du formulaire, en paires [libellé FR, valeur lisible], dans
  # l'ordre du formulaire. Les vides sont écartés : une fiche d'inscription ne
  # gagne rien à afficher vingt lignes « — ».
  def participant_form_answers(participant)
    data = participant.form_data.presence || {}
    keys = FORM_DATA_ORDER & data.keys
    keys += (data.keys - FORM_DATA_ORDER)
    keys.filter_map do |key|
      value = form_answer_value(key, data[key], participant)
      next if value.blank?

      [ t("academio.form_data.#{key}", default: key.humanize), value ]
    end
  end

  # Une réponse rendue lisible : les cases cochées arrivent en « 1 »/« 0 », les
  # choix multiples en tableau. Le reste est rendu tel qu'il a été soumis — c'est
  # une trace, pas une reformulation.
  def form_answer_value(key, raw, participant = nil)
    # 2026-12-22 : les choix du formulaire arrivent en codes (`transfer`, `full`,
    # `seeking`, `cat-51`) ; on les rend dans les mots du formulaire.
    if raw.is_a?(String) && (choice = form_choice_label(key.to_s, raw.strip, participant))
      return choice
    end

    case raw
    when true, false then raw ? t("academio.form_answers.yes") : t("academio.form_answers.no")
    when Array then raw.compact_blank.join(", ")
    when Hash then raw.map { |k, v| "#{k} : #{v}" }.join(", ")
    else
      value = raw.to_s.strip
      return "" if value.blank?
      return t("academio.form_answers.yes") if value == "1" && key.to_s.end_with?("consent", "opt_in", "terms")
      return t("academio.form_answers.no") if value == "0" && key.to_s.end_with?("consent", "opt_in", "terms")

      value
    end
  end

  # Le tarif (`cat-<id>` / `pack-<id>`) ne se nomme que s'il est bien celui de
  # l'inscription : un id tapé à la main ne lit jamais le tarif d'une autre session.
  def form_choice_label(key, value, participant = nil)
    return nil if value.blank?

    case key
    when "payment_method" then t("academio.payment_choice.methods.#{value}", default: value)
    when "payment_type" then t("academio.payment_choice.types.#{value}", default: value)
    when "carpooling" then t("academio.carpooling.#{value}", default: value)
    when "pricing"
      kind, id = value.split("-", 2)
      record = case kind
      when "cat" then participant&.participant_category
      when "pack" then participant&.registration_packs&.map(&:training_pack)&.compact&.find { |p| p.id.to_s == id }
      end
      record = nil unless record&.id.to_s == id
      record && (record.try(:label).presence || record.try(:name).presence)
    end
  end

  # DOM id stable d'une cellule de la matrice de présences (Turbo Stream replace).
  # Basé sur les ids de Recording (session × participant), uniques dans l'activité.
  def attendance_cell_id(schedule_entry_recording_id, participant_recording_id)
    "att-cell-#{schedule_entry_recording_id}-#{participant_recording_id}"
  end

  # Un taux (0.0..1.0) rendu en pourcentage entier, ou « — » quand il est indéfini
  # (dénominateur nul : ni quota, ni sessions×inscrits). Reporting Academio (6b.2).
  def academio_rate(value)
    return t("academio.reporting.na") if value.nil?
    number_to_percentage(value * 100, precision: 0)
  end

  # CAPACITÉ D'UNE ACTIVITÉ — définition UNIQUE, partagée par la carte d'activité et le
  # reporting. Il existait deux sources de vérité concurrentes : le champ « Places »
  # (Project#max_participants, éditable sur la fiche) et la somme des quotas de catégories
  # de participants. Le reporting n'utilisait que la seconde — une activité avec 18 places
  # déclarées affichait donc « — » de quota, et le remplissage était incalculable.
  #
  # Règle retenue : les PLACES de l'activité priment (c'est la limite physique/pédagogique :
  # la salle, le formateur). Les quotas de catégories ne sont que des sous-allocations par
  # tarif ; on ne s'en sert que si aucune place n'est déclarée. nil = illimité (« — »).
  def academy_capacity(activity, categories_quota = 0)
    places = activity.max_participants.to_i
    return places if places.positive?

    q = categories_quota.to_i
    q.positive? ? q : nil
  end

  # Plage de dates d'une activité, compactée à la lecture humaine :
  #   même jour            → « 5 sept. 2026 »
  #   même mois            → « 23 – 24 janv. 2027 »
  #   même année           → « 19 sept. – 12 juin 2027 »  (rare, mais possible)
  #   années différentes   → « 19 sept. 2026 – 12 juin 2027 »
  # Jamais deux fois l'année quand une seule suffit — la carte est étroite.
  def academio_date_range(starts_on, ends_on)
    return nil if starts_on.blank?
    return l(starts_on, format: :long_day) if ends_on.blank? || ends_on == starts_on

    if starts_on.year == ends_on.year
      if starts_on.month == ends_on.month
        "#{starts_on.day} – #{l(ends_on, format: :long_day)}"
      else
        "#{l(starts_on, format: :short_day)} – #{l(ends_on, format: :long_day)}"
      end
    else
      "#{l(starts_on, format: :long_day)} – #{l(ends_on, format: :long_day)}"
    end
  end

  # Badge de statut d'une activité (idée → annulée). Rendu façon pastille teintée,
  # cohérent avec les badges de la maquette. Renvoie [classes_tailwind, libellé].
  ACADEMY_STATUS_BADGE = {
    "idea"      => "bg-humus-50 text-humus-600 ring-humus-200",
    "planned"   => "bg-brand-50 text-brand-600 ring-brand-200",
    "published" => "bg-feuille-50 text-feuille-700 ring-feuille-200",
    "confirmed" => "bg-success-50 text-success-700 ring-success-100",
    "done"      => "bg-loam-100 text-loam-500 ring-loam-200",
    "cancelled" => "bg-danger-50 text-danger-700 ring-danger-100"
  }.freeze

  # Refonte, étape 6 — la pastille du PARCOURS d'une session (Project#academy_stage).
  ACADEMY_STAGE_BADGE = {
    "preparing" => "bg-loam-100 text-loam-600 ring-loam-200",
    "open"      => "bg-brand-50 text-brand-600 ring-brand-200",
    "confirmed" => "bg-success-50 text-success-700 ring-success-100",
    "running"   => "bg-humus-50 text-humus-600 ring-humus-200",
    "done"      => "bg-loam-100 text-loam-500 ring-loam-200",
    "closed"    => "bg-loam-100 text-loam-500 ring-loam-200",
    "cancelled" => "bg-danger-50 text-danger-700 ring-danger-100"
  }.freeze

  def academy_stage_badge(stage)
    [ ACADEMY_STAGE_BADGE.fetch(stage.to_s, ACADEMY_STAGE_BADGE["preparing"]), t("academio.stage.#{stage}") ]
  end

  def academy_status_badge(status)
    classes = ACADEMY_STATUS_BADGE[status.to_s] || ACADEMY_STATUS_BADGE["planned"]
    [ classes, t("academio.status.#{status}", default: status.to_s.humanize) ]
  end

  # ── LE REGISTRE DE COULEUR DES MONTANTS (#1017) ────────────────────────────
  #
  # Écrit une fois, lu par les DEUX surfaces du bilan — la lentille et la
  # sous-page de l'outil. Ces deux règles vivaient en lambdas dans la vue du
  # Bilan de la lentille ; la sous-page en aurait fait une seconde copie, et
  # deux copies d'une règle de couleur finissent par diverger, exactement comme
  # deux copies d'un calcul.
  #
  # La règle qui compte : **zéro est NEUTRE**. Un solde nul peint en vert ou en
  # rouge affirme une information qui n'existe pas.
  def finance_net_class(cents)
    c = cents.to_i
    return "text-loam-300" if c.zero?
    c.negative? ? "text-danger-600" : "text-feuille-600"
  end

  # Un montant qui n'est PAS un solde (une recette, une dépense) : la couleur
  # donnée s'il porte quelque chose, le neutre s'il est à zéro.
  def finance_amount_class(cents, klass) = cents.to_i.zero? ? "text-loam-300" : klass

  # ÉTAT DE PAIEMENT d'une inscription, lu d'un coup d'œil sur le bureau des
  # inscriptions : soldé / acompte reçu / rien reçu / gratuit — et « à rembourser »
  # quand une inscription annulée garde de l'argent encaissé. Renvoie
  # [classes_pastille, libellé, état] ; état :free rend la pastille inutile (tiret).
  # #1076 — l'état `:covered` s'ajoute : l'accompagnant·e d'un pack ne doit RIEN,
  # sa place est payée par le pack de la personne principale. Sans lui, iel
  # tombait dans `:unpaid` (« Rien reçu », teinte danger) et le résumé l'accusait.
  # Il passe AVANT `:free` : « gratuit » et « déjà payé par quelqu'un d'autre » se
  # ressemblent au calcul (dû = 0) et ne se ressemblent pas du tout à la lecture.
  def participant_payment_state(participant)
    expected = participant.expected_cents
    paid = participant.paid_cents
    state =
      if (participant.status == "cancelled" || participant.activity_cancelled?) && paid.positive? then :refund_due
      elsif participant.activity_cancelled?                  then :activity_cancelled
      elsif participant.covered_by_pack?                     then :covered
      elsif expected.zero?                                   then :free
      elsif paid >= expected                                 then :settled
      elsif paid.positive?                                   then :partial
      else :unpaid
      end
    classes = {
      settled: "bg-success-50 text-success-700 ring-success-100",
      covered: "bg-success-50 text-success-700 ring-success-100",
      partial: "bg-humus-50 text-humus-600 ring-humus-200",
      unpaid: "bg-danger-50 text-danger-700 ring-danger-100",
      refund_due: "bg-danger-50 text-danger-700 ring-danger-100",
      free: "bg-loam-100 text-loam-500 ring-loam-200",
      activity_cancelled: "bg-loam-100 text-loam-500 ring-loam-200"
    }[state]
    [ classes, participant_payment_state_label(participant, state), state ]
  end

  # Échéancier (2026-10-20) — la pastille d'une échéance : payée, en retard,
  # payée en partie, à venir. Rend [classes, libellé].
  def installment_state_pill(installment, today = Date.current)
    state = installment.state(today)
    classes = {
      paid: "bg-success-50 text-success-700 ring-success-100",
      overdue: "bg-danger-50 text-danger-700 ring-danger-100",
      partial: "bg-humus-50 text-humus-600 ring-humus-200",
      upcoming: "bg-loam-50 text-loam-500 ring-loam-200"
    }[state]
    label = state == :partial ? t("echeancier.state.partial", amount: eur_cents(installment.remaining_cents)) : t("echeancier.state.#{state}")
    [ classes, label, state ]
  end

  # Le libellé nomme la personne quand il le peut : « Couvert par le pack de
  # Patricia Fischbach » dit à qui parler ; « Couvert par le pack » tout court, quand
  # le lien existe sans nom lisible, ne ment pas pour autant.
  def participant_payment_state_label(participant, state)
    return t("academio.plist.payment_state.#{state}") unless state == :covered

    name = participant.pack_payer_name
    return t("academio.plist.payment_state.covered_unnamed") if name.blank?

    t("academio.plist.payment_state.covered", name: name)
  end

  # #1076 — LE RESTE, DIT SANS ACCUSER TOUT LE MONDE. « 5 inscriptions n'ont pas
  # soldé » mettait dans le même sac un acompte reçu et rien reçu : la phrase
  # accusait celles et ceux qui avaient payé ce qu'on leur avait demandé. Les deux
  # cas se comptent séparément et se lisent séparément.
  def academio_outstanding_label(partial:, unpaid:)
    parts = []
    parts << t("academio.plist.outstanding_partial", count: partial) if partial.positive?
    parts << t("academio.plist.outstanding_unpaid", count: unpaid) if unpaid.positive?
    parts.any? ? parts.join(" · ") : t("academio.plist.outstanding", count: 0)
  end

  # Pastille de statut d'une INSCRIPTION (pas de l'activité) — le registre visuel
  # suit la même grammaire que les badges d'activité : teinte douce + ring.
  PARTICIPANT_STATUS_BADGE = {
    "confirmed"  => "bg-success-50 text-success-700 ring-success-100",
    "registered" => "bg-brand-50 text-brand-600 ring-brand-200",
    "waitlist"   => "bg-humus-50 text-humus-600 ring-humus-200",
    "cancelled"  => "bg-loam-100 text-loam-500 ring-loam-200"
  }.freeze

  def participant_status_badge(status)
    classes = PARTICIPANT_STATUS_BADGE[status.to_s] || PARTICIPANT_STATUS_BADGE["registered"]
    [ classes, t("academio.participant_status.#{status}", default: status.to_s.humanize) ]
  end

  # RÉSUMÉ DU GABARIT d'un type d'activité — « 3 tarifs · 1 pack · 2 formateurs ».
  #
  # Deux défauts réparés d'un coup :
  #   1. le pluriel était CASSÉ (« 1 packs », « 1 tâches », « 1 formateurs ») : le libellé
  #      était un nom figé, sans `count:` — visible à l'œil nu, et ça ruinait la crédibilité
  #      de l'écran entier ;
  #   2. les badges n'apparaissaient QUE si n > 0, si bien que le jeu de compteurs changeait
  #      de nature d'une ligne à l'autre — on croyait à un bug. Un jeu de badges est STABLE
  #      ou absent : ici on rend une phrase unique, et « Gabarit vide » quand il n'y a rien.
  TYPE_TEMPLATE_PARTS = %i[categories packs trainers].freeze

  def academio_type_template_summary(type)
    counts = {
      categories: type.default_categories.size,
      packs: type.default_packs.size,
      trainers: type.trainer_ids.size
    }
    parts = TYPE_TEMPLATE_PARTS.filter_map do |key|
      n = counts[key]
      t("academio.types.template.#{key}", count: n) if n.positive?
    end
    parts.any? ? parts.join(" · ") : t("academio.types.template.empty")
  end

  # Nom FR humain d'une couleur de la palette TrainingType::COLORS — pour le
  # nuancier (aria-label/title des pastilles). Jamais d'hex brut face à l'humain.
  TRAINING_COLOR_NAMES = {
    "#EF4444" => "Rouge",      "#F97316" => "Orange",     "#F59E0B" => "Ambre",
    "#EAB308" => "Jaune",      "#84CC16" => "Vert clair", "#22C55E" => "Vert",
    "#14B8A6" => "Vert d'eau", "#06B6D4" => "Bleu ciel",  "#3B82F6" => "Bleu",
    "#6366F1" => "Indigo",     "#8B5CF6" => "Violet",     "#A855F7" => "Pourpre",
    "#EC4899" => "Rose",       "#F43F5E" => "Framboise",  "#78716C" => "Taupe",
    "#6B7280" => "Gris"
  }.freeze

  def academio_color_name(hex)
    TRAINING_COLOR_NAMES.fetch(hex.to_s.upcase, hex)
  end

  # Compresse des congés (TrainingHoliday) en plages de jours consécutifs partageant
  # le même libellé — « 6 juil. – 23 août » plutôt que 49 pastilles. Rend des
  # tableaux [premier_jour, dernier_jour, libellé]. (Planning + liste des congés.)
  # La règle vit au modèle (`TrainingHoliday.ranges`) : l'API la lit aussi.
  def academio_holiday_ranges(holidays) = TrainingHoliday.ranges(holidays)

  # Upcoming through the last day of the activity, or while it has no date.
  # `Project#academy_sessions_past?` is the same cut the public form uses.
  def academio_upcoming_session?(project) = !project.academy_sessions_past?

  # La validité d'un code promo, dite comme on la lit : « du 1 nov. au 30 nov. »,
  # « à partir du 1 nov. », « jusqu'au 30 nov. ».
  def academio_promo_validity(promo)
    from = promo.starts_on && l(promo.starts_on, format: :short)
    to   = promo.ends_on && l(promo.ends_on, format: :short)
    if from && to then t("academio.promo_codes.validity.between", from: from, to: to)
    elsif from    then t("academio.promo_codes.validity.from", from: from)
    elsif to      then t("academio.promo_codes.validity.until", to: to)
    end
  end

  # PLAGE HORAIRE d'une séance — « 09:00 – 17:00 ». Le planning n'affichait que l'heure de
  # DÉBUT : une journée de 8 h et un atelier de 3 h y étaient strictement indiscernables.
  # C'était le défaut le plus coûteux de l'écran.
  #   journée entière     → « Journée »
  #   pas d'heure de fin  → « 09:00 »
  #   fin un autre jour   → « 09:00 → 17:00 » (le sens de la flèche dit le débordement)
  def academio_session_time(session)
    return t("academio.all_day") if session.all_day

    starts = l(session.starts_at, format: "%H:%M")
    return starts if session.ends_at.blank?

    ends = l(session.ends_at, format: "%H:%M")
    if session.ends_at.to_date == session.starts_at.to_date
      "#{starts} – #{ends}"
    else
      "#{starts} → #{ends}"
    end
  end

  # Libellé d'une séance (Recording de ScheduleEntry) : titre + date. Utilisé par
  # les retours de séance (6b.2) pour le select et les groupes de la liste.
  def session_label(recording)
    entry = recording.recordable
    date = entry.starts_at ? l(entry.starts_at.to_date, format: "%-d %b %Y").capitalize : nil
    [ recording.title.presence, date ].compact.join(" · ")
  end
end
